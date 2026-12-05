// Container WiFi vendor HAL "impl" for redroid: compiled as
// vendor/lib64/libwifi_hal_1_0.so and loaded by the wifi@1.0-service via
// /vendor/etc/wifi/vendor_hals/*.xml.
//
// redroid containers have no nl80211 device. The container's eth0 is renamed
// to wlan0 at boot (redroid-mock.rc), and this stub presents it to the
// framework: iface enumeration returns the single "wlan0" iface, link-layer
// info reports a fake association, gscan finishes immediately with zero
// results, and every driver command succeeds as a no-op. The caller
// (wifi_legacy_hal.cpp) pre-fills the function table with stubs; we only
// overwrite entries whose semantics matter.
#include <cerrno>
#include <cstdio>
#include <cstring>
#include <thread>
#include <unistd.h>

#include <fcntl.h>
#include <net/if.h>
#include <poll.h>

#include <hardware_legacy/wifi_hal.h>

namespace {
struct FakeIface {
  char name[16];
};
// wifi_get_ifaces returns an ARRAY of iface handles (wifi_interface_handle*):
// each element is the pointer value itself, not a pointer to a struct.
FakeIface g_fake_iface_store = {{"wlan0"}};
wifi_interface_handle g_fake_ifaces[1] = {
    reinterpret_cast<wifi_interface_handle>(&g_fake_iface_store)};

struct HalState {
  int pipe_fd[2] = {-1, -1};
  wifi_handle handle = nullptr;
  bool terminating = false;
};
HalState g_state;

wifi_error no_op_initialize(wifi_handle* h) {
  if (pipe2(g_state.pipe_fd, O_CLOEXEC) != 0) return WIFI_ERROR_UNKNOWN;
  g_state.terminating = false;
  g_state.handle = reinterpret_cast<wifi_handle>(&g_state);
  *h = g_state.handle;
  return WIFI_SUCCESS;
}
void no_op_event_loop(wifi_handle) {
  struct pollfd pfd = {g_state.pipe_fd[0], POLLIN, 0};
  while (::poll(&pfd, 1, -1) > 0) {
    if (pfd.revents & POLLIN) break;
  }
}
void no_op_cleanup(wifi_handle h, wifi_cleaned_up_handler cb) {
  g_state.terminating = true;
  if (g_state.pipe_fd[1] >= 0) {
    char b = 1;
    ssize_t r = ::write(g_state.pipe_fd[1], &b, 1);
    (void)r;
  }
  // The caller registers an async stop-completion callback; invoke it after
  // a brief delay from a detached thread (mirrors real HALs tearing down).
  if (cb) {
    std::thread([cb, h] {
      ::usleep(50 * 1000);
      cb(h);
    }).detach();
  }
}
wifi_error get_features(wifi_interface_handle, feature_set* f) {
  if (f) *f = 0;
  return WIFI_SUCCESS;
}
wifi_error get_stub_version(wifi_interface_handle, char* v, int l) {
  if (v && l > 0) snprintf(v, (size_t)l, "stub");
  return WIFI_SUCCESS;
}
wifi_error get_driver_version(wifi_interface_handle, char* v, int l) {
  if (v && l > 0) snprintf(v, (size_t)l, "stub");
  return WIFI_SUCCESS;
}
wifi_error get_ifaces(wifi_handle, int* num, wifi_interface_handle** ifaces) {
  if (ifaces) *ifaces = g_fake_ifaces;
  if (num) *num = 1;
  return WIFI_SUCCESS;
}
wifi_error get_iface_name(wifi_interface_handle iface, char* name, size_t len) {
  FakeIface* fi = reinterpret_cast<FakeIface*>(iface);
  if (name && len > 0) snprintf(name, len, "%s", fi->name);
  return WIFI_SUCCESS;
}

// STA virtual iface creation: the boot rc has already renamed eth0 -> wlan0,
// so succeed for that exact name; the service verifies via if_nametoindex.
wifi_error virtual_iface_create(wifi_handle, const char* ifname, wifi_interface_type) {
  return strcmp(ifname, "wlan0") == 0 ? WIFI_SUCCESS : WIFI_ERROR_NOT_SUPPORTED;
}
wifi_error virtual_iface_delete(wifi_handle, const char*) {
  return WIFI_SUCCESS;
}

// supported iface name query (used by getSupportedIfaceName).
wifi_error get_supported_iface_name(wifi_handle, u32, char* name, size_t len) {
  if (name && len > 0) snprintf(name, len, "wlan0");
  return WIFI_SUCCESS;
}

// scan via gscan: no real scan support — report that scanning is not
// supported (framework then keeps the toggle on without scan loops).
wifi_error start_gscan(wifi_request_id, wifi_interface_handle, wifi_scan_cmd_params,
                       wifi_scan_result_handler) {
  return WIFI_ERROR_NOT_SUPPORTED;
}
wifi_error stop_gscan(wifi_request_id, wifi_interface_handle) {
  return WIFI_SUCCESS;
}
wifi_error get_gscan_capabilities(wifi_interface_handle, wifi_gscan_capabilities* caps) {
  if (caps) memset(caps, 0, sizeof(*caps));
  return WIFI_SUCCESS;
}

// link stats: report a healthy fake association (see wifi_iface_stat layout;
// the embedded link-layer info carries the connection state).
wifi_error get_link_stats(wifi_request_id id, wifi_interface_handle,
                          wifi_stats_result_handler handler) {
  if (handler.on_link_stats_results) {
    static wifi_iface_stat st;
    memset(&st, 0, sizeof(st));
    st.iface = g_fake_ifaces[0];
    wifi_interface_link_layer_info& info = st.info;
    info.mode = WIFI_INTERFACE_STA;
    info.state = WIFI_ASSOCIATED;
    info.roaming = WIFI_ROAMING_IDLE;
    info.capabilities = 0;
    memcpy(info.ssid, "AndroidWifi", 12);
    memcpy(info.bssid, "\x02\x42\x42\x42\x42\x42", 6);
    memcpy(info.mac_addr, "\x02\x42\x42\x42\x42\x43", 6);
    memcpy(info.country_str, "US", 3);
    st.beacon_rx = 1;
    handler.on_link_stats_results(id, &st, 0, nullptr);
  }
  return WIFI_SUCCESS;
}
wifi_error set_link_stats(wifi_interface_handle, wifi_link_layer_params) {
  return WIFI_SUCCESS;
}
wifi_error clear_link_stats(wifi_interface_handle, u32, u32*, u8, u8*) {
  return WIFI_SUCCESS;
}
}  // namespace

extern "C" wifi_error init_wifi_vendor_hal_func_table(wifi_hal_fn* fn) {
  if (fn == nullptr) return WIFI_ERROR_UNKNOWN;
  fn->wifi_initialize = no_op_initialize;
  fn->wifi_event_loop = no_op_event_loop;
  fn->wifi_cleanup = no_op_cleanup;
  fn->wifi_get_supported_feature_set = get_features;
  fn->wifi_get_driver_version = get_driver_version;
  fn->wifi_get_firmware_version = get_stub_version;
  fn->wifi_get_ifaces = get_ifaces;
  fn->wifi_get_iface_name = get_iface_name;
  fn->wifi_virtual_interface_create = virtual_iface_create;
  fn->wifi_virtual_interface_delete = virtual_iface_delete;
  fn->wifi_get_supported_iface_name = get_supported_iface_name;
  fn->wifi_set_country_code = [](wifi_interface_handle, const char*) { return WIFI_SUCCESS; };
  fn->wifi_get_link_stats = get_link_stats;
  fn->wifi_set_link_stats = set_link_stats;
  fn->wifi_clear_link_stats = clear_link_stats;
  fn->wifi_start_gscan = start_gscan;
  fn->wifi_stop_gscan = stop_gscan;
  fn->wifi_get_gscan_capabilities = get_gscan_capabilities;
  return WIFI_SUCCESS;
}
