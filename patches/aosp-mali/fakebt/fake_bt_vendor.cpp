/*
 * Fake Bluetooth vendor library for redroid.
 *
 * The AOSP HIDL HAL (android.hardware.bluetooth@1.1-service) dlopens
 * "libbt-vendor.so" and expects a bt_vendor_interface_t.  This library
 * provides a userspace HCI controller over a socketpair, so Bluetooth can
 * start in a container without /dev/vhci, kernel Bluetooth or a real UART.
 */
#define LOG_TAG "libbt-vendor-fake"

#include <errno.h>
#include <pthread.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

#include <atomic>
#include <cstdint>
#include <vector>

#include <log/log.h>

#include "bt_vendor_lib.h"

namespace {

const bt_vendor_callbacks_t* g_callbacks = nullptr;
int g_hal_fd = -1;
int g_dev_fd = -1;
pthread_t g_thread;
std::atomic<bool> g_running{false};
uint8_t g_bdaddr[6] = {0x02, 0x00, 0x00, 0x00, 0x00, 0x01};

void write_all(int fd, const uint8_t* data, size_t len) {
  size_t off = 0;
  while (off < len) {
    ssize_t n = write(fd, data + off, len - off);
    if (n < 0) {
      if (errno == EINTR) continue;
      break;
    }
    if (n == 0) break;
    off += static_cast<size_t>(n);
  }
}

// payload: event code, parameter length, parameters...
void send_event(const std::vector<uint8_t>& payload) {
  if (g_dev_fd < 0) return;
  std::vector<uint8_t> pkt;
  pkt.reserve(payload.size() + 1);
  pkt.push_back(0x04);  // H4 event
  pkt.insert(pkt.end(), payload.begin(), payload.end());
  write_all(g_dev_fd, pkt.data(), pkt.size());
}

void send_cmd_complete(uint16_t opcode, const uint8_t* params, size_t plen) {
  std::vector<uint8_t> ev;
  ev.push_back(0x0e);  // HCI Command Complete
  ev.push_back(static_cast<uint8_t>(4 + plen));  // num + opcode + status + params
  ev.push_back(0x01);  // Num_HCI_Command_Packets
  ev.push_back(static_cast<uint8_t>(opcode & 0xff));
  ev.push_back(static_cast<uint8_t>((opcode >> 8) & 0xff));
  ev.push_back(0x00);  // status success
  if (params != nullptr && plen > 0) {
    ev.insert(ev.end(), params, params + plen);
  }
  send_event(ev);
}

void send_cmd_complete(uint16_t opcode, std::initializer_list<uint8_t> params) {
  std::vector<uint8_t> p(params);
  send_cmd_complete(opcode, p.data(), p.size());
}

void send_cmd_status(uint16_t opcode) {
  uint8_t ev[6] = {0x0f, 0x04, 0x00, 0x01,
                   static_cast<uint8_t>(opcode & 0xff),
                   static_cast<uint8_t>((opcode >> 8) & 0xff)};
  send_event(std::vector<uint8_t>(ev, ev + sizeof(ev)));
}

void send_le_advertising_report() {
  // HCI LE Advertising Report, one fake "FakeBT" device.
  const uint8_t addr[6] = {0x11, 0x22, 0x33, 0x44, 0x55, 0x66};
  const uint8_t ad[] = {0x02, 0x01, 0x06, 0x07, 0x09,
                        'F',  'a',  'k',  'e',  'B',  'T'};
  std::vector<uint8_t> ev;
  ev.push_back(0x3e);                         // LE Meta Event
  ev.push_back(static_cast<uint8_t>(12 + sizeof(ad)));
  ev.push_back(0x02);                         // Advertising Report
  ev.push_back(0x01);                         // Num_Reports
  ev.push_back(0x00);                         // Event_Type: connectable undirected
  ev.push_back(0x00);                         // Address_Type: public
  ev.insert(ev.end(), addr, addr + 6);
  ev.push_back(sizeof(ad));
  ev.insert(ev.end(), ad, ad + sizeof(ad));
  ev.push_back(0xbf);                         // RSSI -65
  send_event(ev);
}

void send_inquiry_result() {
  const uint8_t addr[6] = {0x11, 0x22, 0x33, 0x44, 0x55, 0x66};
  std::vector<uint8_t> ev;
  ev.push_back(0x02);  // Inquiry Result
  ev.push_back(15);    // plen
  ev.push_back(1);     // Num_Responses
  ev.insert(ev.end(), addr, addr + 6);
  ev.push_back(0x00);  // Page_Scan_Repetition_Mode
  ev.push_back(0x00);  // Reserved
  ev.push_back(0x1f);  // Class of Device
  ev.push_back(0x00);
  ev.push_back(0x00);  // Clock_Offset
  ev.push_back(0x00);
  ev.push_back(0xbf);  // RSSI
  send_event(ev);
  send_event({0x01, 0x01, 0x00});  // Inquiry Complete
}

struct DelayedEvent {
  int kind;
};

void* delayed_event_thread(void* arg) {
  int kind = *static_cast<int*>(arg);
  delete static_cast<int*>(arg);
  usleep(200 * 1000);
  if (kind == 1) {
    send_le_advertising_report();
  } else if (kind == 2) {
    send_inquiry_result();
  }
  return nullptr;
}

void schedule_event(int kind) {
  int* arg = new int(kind);
  pthread_t t;
  if (pthread_create(&t, nullptr, delayed_event_thread, arg) == 0) {
    pthread_detach(t);
  } else {
    delete arg;
  }
}

void handle_command(uint16_t opcode, const uint8_t* params, uint8_t plen) {
  ALOGI("fakebt: HCI cmd 0x%04x plen=%u", opcode, plen);

  switch (opcode) {
    case 0x0c03:  // Reset
      send_cmd_complete(opcode, {});
      break;

    case 0x1001: {  // Read Local Version Information
      // hci_version, hci_revision, lmp_version, manufacturer, lmp_subversion
      send_cmd_complete(opcode, {0x0b, 0x00, 0x00, 0x0b, 0x0f, 0x00,
                                 0x00, 0x00});
      break;
    }

    case 0x1002: {  // Read Local Supported Commands (64 bytes)
      std::vector<uint8_t> v(64, 0xff);
      send_cmd_complete(opcode, v.data(), v.size());
      break;
    }

    case 0x1003: {  // Read Local Supported Features
      send_cmd_complete(opcode, {0xff, 0xff, 0xff, 0xff, 0x5b, 0x87, 0x7b,
                                 0x87});
      break;
    }

    case 0x1004: {  // Read Local Extended Features
      send_cmd_complete(
          opcode,
          {static_cast<uint8_t>(params && plen >= 1 ? params[0] : 0x00),
           0x00, 0xff, 0xff, 0xff, 0xff, 0x5b, 0x87, 0x7b, 0x87});
      break;
    }

    case 0x1005:  // Read Buffer Size
      send_cmd_complete(opcode, {0x00, 0x04, 0xff, 0x0a, 0x00, 0x0a, 0x00});
      break;

    case 0x1009: {  // Read BD_ADDR
      send_cmd_complete(opcode,
                        {g_bdaddr[0], g_bdaddr[1], g_bdaddr[2], g_bdaddr[3],
                         g_bdaddr[4], g_bdaddr[5]});
      break;
    }

    case 0x0c14: {  // Read Local Name (248 bytes)
      std::vector<uint8_t> v(248, 0x00);
      const char name[] = "redroid-fake";
      memcpy(v.data(), name, sizeof(name) - 1);
      send_cmd_complete(opcode, v.data(), v.size());
      break;
    }

    case 0x0c23:  // Read Class of Device
      send_cmd_complete(opcode, {0x1f, 0x00, 0x00});
      break;

    case 0x0c25:  // Read Voice Setting
      send_cmd_complete(opcode, {0x60, 0x00});
      break;

    case 0x0c09:  // Read PIN Type
    case 0x0c19:  // Read Scan Enable
    case 0x0c1f:  // Read Authentication Enable
    case 0x0c21:  // Read Encryption Mode
    case 0x0c29:  // Read Num Broadcast Retransmissions
    case 0x0c2b:  // Read Hold Mode Activity
    case 0x0c2d:  // Read Transmit Power Level
    case 0x0c2e:  // Read SCO Flow Control Enable
    case 0x0c3d:  // Read Page Scan Mode
    case 0x0c42:  // Read Inquiry Scan Type
    case 0x0c44:  // Read Inquiry Mode
    case 0x0c46:  // Read Page Scan Type
    case 0x0c48:  // Read AFH Assessment Mode
    case 0x0c55:  // Read Simple Pairing Mode
    case 0x0c58:  // Read Inquiry TX Power Level
      send_cmd_complete(opcode, {0x00});
      break;

    case 0x0c15:  // Read Connection Accept Timeout
    case 0x0c17:  // Read Page Timeout
    case 0x0c27:  // Read Automatic Flush Timeout
    case 0x0c36:  // Read Link Supervision Timeout
      send_cmd_complete(opcode, {0x00, 0x00});
      break;

    case 0x0c1b:  // Read Page Scan Activity
    case 0x0c1d:  // Read Inquiry Scan Activity
      send_cmd_complete(opcode, {0x00, 0x08, 0x12, 0x00});
      break;

    case 0x0c0d:  // Read Stored Link Key
      send_cmd_complete(opcode, {0x00, 0x00, 0x00, 0x00});
      break;

    case 0x0c39:  // Read Current IAC LAP
      send_cmd_complete(opcode, {0x01, 0x33, 0x8b, 0x9e});
      break;

    case 0x0c38:  // Read Number of Supported IAC
      send_cmd_complete(opcode, {0x01});
      break;

    case 0x0c5b:  // Read Default Erroneous Data Reporting
      send_cmd_complete(opcode, {0x00});
      break;

    case 0x2001:  // LE Set Event Mask
      send_cmd_complete(opcode, {});
      break;

    case 0x2002:  // LE Read Buffer Size V1
      send_cmd_complete(opcode, {0xfb, 0x00, 0x0a});
      break;

    case 0x2003:  // LE Read Local Supported Features
      // Basic LE only (no LL Privacy / 2M PHY / extended advertising), so the
      // host stays on the legacy scan/advertising command path we emulate.
      send_cmd_complete(opcode, {0x3f, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
                                 0x00});
      break;

    case 0x2007:  // LE Read Advertising Channel TX Power
      send_cmd_complete(opcode, {0x00});
      break;

    case 0x2018:  // LE Rand
      send_cmd_complete(opcode, {0x01, 0x23, 0x45, 0x67, 0x89, 0xab, 0xcd,
                                 0xef});
      break;

    case 0x200f:  // LE Read Filter Accept List Size
      send_cmd_complete(opcode, {0x10});
      break;

    case 0x201c:  // LE Read Supported States
      send_cmd_complete(opcode, {0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
                                 0xff});
      break;

    case 0x2023:  // LE Read Suggested Default Data Length
      send_cmd_complete(opcode, {0xfb, 0x00, 0x90, 0x01});
      break;

    case 0x202a:  // LE Read Resolving List Size
      send_cmd_complete(opcode, {0x10});
      break;

    case 0x202f:  // LE Read Maximum Data Length
      send_cmd_complete(opcode, {0xfb, 0x00, 0x90, 0x01, 0xfb, 0x00, 0x90,
                                 0x01});
      break;

    case 0x203a:  // LE Read Maximum Advertising Data Length
      send_cmd_complete(opcode, {0x72, 0x06});
      break;

    case 0x203b:  // LE Read Number of Supported Advertising Sets
      send_cmd_complete(opcode, {0x01});
      break;

    case 0x2060:  // LE Read Buffer Size V2
      send_cmd_complete(opcode, {0xfb, 0x00, 0x0a, 0xfb, 0x00, 0x0a});
      break;

    case 0x200c:  // LE Set Scan Enable
      send_cmd_complete(opcode, {});
      if (plen >= 1 && params[0] == 0x01) schedule_event(1);
      break;

    case 0xfd53:  // HCI_BLE_VENDOR_CAP (Android vendor capabilities)
      // adv_inst_max, rpa_offloading, tot_scan_results_strg (2),
      // max_irk_list_sz, filter_support, max_filter, energy_support
      send_cmd_complete(opcode, {0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
                                 0x00});
      break;

    case 0x0401:  // Inquiry
      send_cmd_status(opcode);
      schedule_event(2);
      break;

    case 0x0402:  // Inquiry Cancel
      send_cmd_complete(opcode, {});
      break;

    default:
      // Most HCI commands only need a successful Command Complete.  Commands
      // that need richer return parameters are handled above.
      send_cmd_complete(opcode, {});
      break;
  }
}

void* controller_thread(void*) {
  std::vector<uint8_t> acc;
  uint8_t buf[4096];
  while (g_running.load()) {
    ssize_t n = read(g_dev_fd, buf, sizeof(buf));
    if (n < 0) {
      if (errno == EINTR) continue;
      break;
    }
    if (n == 0) break;
    acc.insert(acc.end(), buf, buf + n);
    for (;;) {
      if (acc.empty()) break;
      uint8_t type = acc[0];
      if (type == 0x01) {  // Command
        if (acc.size() < 4) break;
        uint16_t opcode = static_cast<uint16_t>(acc[1] | (acc[2] << 8));
        uint8_t plen = acc[3];
        if (acc.size() < 4u + plen) break;
        handle_command(opcode, acc.data() + 4, plen);
        acc.erase(acc.begin(), acc.begin() + 4 + plen);
      } else if (type == 0x02) {  // ACL
        if (acc.size() < 5) break;
        uint16_t len = static_cast<uint16_t>(acc[3] | (acc[4] << 8));
        if (acc.size() < 5u + len) break;
        acc.erase(acc.begin(), acc.begin() + 5 + len);
      } else if (type == 0x03) {  // SCO
        if (acc.size() < 4) break;
        uint8_t len = acc[3];
        if (acc.size() < 4u + len) break;
        acc.erase(acc.begin(), acc.begin() + 4 + len);
      } else {
        acc.erase(acc.begin());
      }
    }
  }
  return nullptr;
}

int open_userial(int* fd_list) {
  if (g_hal_fd >= 0) {
    fd_list[0] = g_hal_fd;
    return 1;
  }
  int fds[2];
  if (socketpair(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0, fds) != 0) {
    ALOGE("fakebt: socketpair failed: %s", strerror(errno));
    return -1;
  }
  g_hal_fd = fds[0];
  g_dev_fd = fds[1];
  g_running.store(true);
  if (pthread_create(&g_thread, nullptr, controller_thread, nullptr) != 0) {
    ALOGE("fakebt: controller thread failed: %s", strerror(errno));
    close(g_hal_fd);
    close(g_dev_fd);
    g_hal_fd = g_dev_fd = -1;
    g_running.store(false);
    return -1;
  }
  fd_list[0] = g_hal_fd;
  return 1;
}

void close_userial() {
  if (g_hal_fd < 0 && g_dev_fd < 0) return;
  g_running.store(false);
  if (g_dev_fd >= 0) {
    shutdown(g_dev_fd, SHUT_RDWR);
    close(g_dev_fd);
    g_dev_fd = -1;
  }
  if (g_hal_fd >= 0) {
    close(g_hal_fd);
    g_hal_fd = -1;
  }
  if (g_thread) {
    pthread_join(g_thread, nullptr);
    g_thread = 0;
  }
}

int fake_init(const bt_vendor_callbacks_t* callbacks,
              unsigned char* local_bdaddr) {
  g_callbacks = callbacks;
  if (local_bdaddr) memcpy(g_bdaddr, local_bdaddr, sizeof(g_bdaddr));
  ALOGI("fakebt: init, bdaddr=%02x:%02x:%02x:%02x:%02x:%02x", g_bdaddr[0],
        g_bdaddr[1], g_bdaddr[2], g_bdaddr[3], g_bdaddr[4], g_bdaddr[5]);
  return 0;
}

int fake_op(bt_vendor_opcode_t opcode, void* param) {
  switch (opcode) {
    case BT_VND_OP_POWER_CTRL:
      return 0;
    case BT_VND_OP_FW_CFG:
      if (g_callbacks && g_callbacks->fwcfg_cb)
        g_callbacks->fwcfg_cb(BT_VND_OP_RESULT_SUCCESS);
      return 0;
    case BT_VND_OP_SCO_CFG:
      if (g_callbacks && g_callbacks->scocfg_cb)
        g_callbacks->scocfg_cb(BT_VND_OP_RESULT_SUCCESS);
      return 0;
    case BT_VND_OP_USERIAL_OPEN:
      return open_userial(static_cast<int*>(param));
    case BT_VND_OP_USERIAL_CLOSE:
      close_userial();
      return 0;
    case BT_VND_OP_GET_LPM_IDLE_TIMEOUT:
      if (param) *static_cast<uint32_t*>(param) = 1000;
      return 0;
    case BT_VND_OP_LPM_SET_MODE:
      if (g_callbacks && g_callbacks->lpm_cb)
        g_callbacks->lpm_cb(BT_VND_OP_RESULT_SUCCESS);
      return 0;
    case BT_VND_OP_LPM_WAKE_SET_STATE:
      return 0;
    case BT_VND_OP_SET_AUDIO_STATE:
      if (g_callbacks && g_callbacks->audio_state_cb)
        g_callbacks->audio_state_cb(BT_VND_OP_RESULT_SUCCESS);
      return 0;
    case BT_VND_OP_EPILOG:
      if (g_callbacks && g_callbacks->epilog_cb)
        g_callbacks->epilog_cb(BT_VND_OP_RESULT_SUCCESS);
      return 0;
    case BT_VND_OP_A2DP_OFFLOAD_START:
    case BT_VND_OP_A2DP_OFFLOAD_STOP: {
      uint8_t handle = 0;
      if (param) {
        handle =
            reinterpret_cast<bt_vendor_op_a2dp_offload_t*>(param)->bta_av_handle;
      }
      if (g_callbacks && g_callbacks->a2dp_offload_cb)
        g_callbacks->a2dp_offload_cb(BT_VND_OP_RESULT_SUCCESS, opcode, handle);
      return 0;
    }
    default:
      return 0;
  }
}

void fake_cleanup() {
  close_userial();
  g_callbacks = nullptr;
}

}  // namespace

extern "C" const bt_vendor_interface_t BLUETOOTH_VENDOR_LIB_INTERFACE = {
    sizeof(bt_vendor_interface_t),
    fake_init,
    fake_op,
    fake_cleanup,
};
