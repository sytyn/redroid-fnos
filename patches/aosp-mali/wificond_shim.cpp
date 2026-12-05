// LD_PRELOAD shim for wificond in containers without cfg80211 (redroid).
//
// wificond sends genl/nl80211 requests with sendto() and waits with poll() +
// read(). In the redroid container the kernel never answers nl80211 lookups
// (family dump / wiphy dump time out), so wificond dies at startup and the
// framework reports "Wi-Fi is disabled".
//
// Strategy: when we recognize a request we can fake (family lookup for
// nl80211, wiphy dump, iface/station/key/scan ops), we do NOT touch the
// kernel at all — the kernel would only stay silent or return ENOENT, and
// either path costs a 4-second poll timeout that breaks the framework's
// startup flow. Instead we answer immediately from the shim on the same fd,
// preserving libnl-free ordering (wificond's sync socket has one in-flight
// request at a time).
//
// Canned replies:
//   - CTRL_CMD_GETFAMILY("nl80211") -> NEWFAMILY(id 27, config/mlme), then DONE
//   - GET_WIPHY dump                -> NEW_WIPHY(phy0), then DONE
//   - NEW/DEL/GET_INTERFACE, NEW/DEL/SET_STATION, GET_PROTOCOL_FEATURES,
//     TRIGGER_SCAN -> ACK (error 0)
//   - GET_SCAN     -> NEW_SCAN_RESULTS, then DONE
//   - everything else -> real kernel pass-through
#include <cerrno>
#include <cstdio>
#include <cstring>
#include <dlfcn.h>
#include <poll.h>

#include <linux/genetlink.h>
#include <linux/netlink.h>
#include <linux/nl80211.h>
#include <sys/socket.h>
#include <net/if.h>
#include <unistd.h>

#include <deque>
#include <map>
#include <mutex>
#include <string>
#include <vector>

namespace {
constexpr uint16_t kNl80211Family = 27;

using poll_t = int (*)(struct pollfd*, nfds_t, int);
using read_t = ssize_t (*)(int, void*, size_t);
using sendto_t = ssize_t (*)(int, const void*, size_t, int, const struct sockaddr*, socklen_t);
poll_t real_poll = nullptr;
read_t real_read = nullptr;
sendto_t real_sendto = nullptr;

#include <android/log.h>
#define SHLOG(...) __android_log_print(ANDROID_LOG_INFO, "wifishim", __VA_ARGS__)

std::mutex g_mu;
struct Reply {
  std::vector<unsigned char> data;
  size_t off = 0;
};
std::map<int, std::deque<Reply>> g_replies;

// ---- message helpers -------------------------------------------------------
void put_attr(std::vector<unsigned char>& b, unsigned short type, const void* p, size_t n) {
  struct nlattr hdr { static_cast<unsigned short>(sizeof(struct nlattr) + n), type };
  const auto* bytes = static_cast<const unsigned char*>(p);
  const auto* hb = reinterpret_cast<const unsigned char*>(&hdr);
  b.insert(b.end(), hb, hb + sizeof(hdr));
  b.insert(b.end(), bytes, bytes + n);
  size_t pad = (4 - (n % 4)) % 4;
  for (size_t i = 0; i < pad; i++) b.push_back(0);
}
void put_u16(std::vector<unsigned char>& b, unsigned short type, uint16_t v) {
  put_attr(b, type, &v, sizeof(v));
}
void put_u32(std::vector<unsigned char>& b, unsigned short type, uint32_t v) {
  put_attr(b, type, &v, sizeof(v));
}

struct MsgBuilder {
  std::vector<unsigned char> b;
  MsgBuilder(uint16_t type, uint16_t flags, uint32_t seq, uint32_t pid, uint8_t genl_cmd) {
    struct nlmsghdr nlh {};
    nlh.nlmsg_len = NLMSG_HDRLEN + GENL_HDRLEN;
    nlh.nlmsg_type = type;
    nlh.nlmsg_flags = flags;
    nlh.nlmsg_seq = seq;
    nlh.nlmsg_pid = pid;
    const auto* pb = reinterpret_cast<const unsigned char*>(&nlh);
    b.insert(b.end(), pb, pb + NLMSG_HDRLEN);
    struct genlmsghdr gl {};
    gl.cmd = genl_cmd;
    gl.version = 1;
    const auto* gb = reinterpret_cast<const unsigned char*>(&gl);
    b.insert(b.end(), gb, gb + GENL_HDRLEN);
  }
  void finalize() {
    auto* nlh = reinterpret_cast<struct nlmsghdr*>(b.data());
    nlh->nlmsg_len = static_cast<uint32_t>(b.size());
  }
};

std::vector<unsigned char> make_done(uint32_t seq, uint32_t pid) {
  std::vector<unsigned char> b;
  struct nlmsghdr nlh {};
  nlh.nlmsg_len = NLMSG_HDRLEN;
  nlh.nlmsg_type = NLMSG_DONE;
  nlh.nlmsg_seq = seq;
  nlh.nlmsg_pid = pid;
  const auto* pb = reinterpret_cast<const unsigned char*>(&nlh);
  b.insert(b.end(), pb, pb + NLMSG_HDRLEN);
  return b;
}

std::vector<unsigned char> make_ack(uint32_t seq, uint32_t pid) {
  std::vector<unsigned char> b;
  struct nlmsghdr nlh {};
  nlh.nlmsg_len = NLMSG_HDRLEN + sizeof(struct nlmsgerr);
  nlh.nlmsg_type = NLMSG_ERROR;
  nlh.nlmsg_seq = seq;
  nlh.nlmsg_pid = pid;
  const auto* pb = reinterpret_cast<const unsigned char*>(&nlh);
  b.insert(b.end(), pb, pb + NLMSG_HDRLEN);
  struct nlmsgerr e {};
  e.error = 0;
  const auto* eb = reinterpret_cast<const unsigned char*>(&e);
  b.insert(b.end(), eb, eb + sizeof(e));
  return b;
}

std::vector<unsigned char> make_family_reply(uint32_t seq, uint32_t pid) {
  MsgBuilder m(GENL_ID_CTRL, NLM_F_MULTI, seq, pid, CTRL_CMD_NEWFAMILY);
  put_u16(m.b, CTRL_ATTR_FAMILY_ID, kNl80211Family);
  put_attr(m.b, CTRL_ATTR_FAMILY_NAME, "nl80211", 8);
  put_u16(m.b, CTRL_ATTR_VERSION, 0);
  put_u32(m.b, CTRL_ATTR_HDRSIZE, 0);
  put_u32(m.b, CTRL_ATTR_MAXATTR, 0);
  std::vector<unsigned char> grp1, grp2;
  put_u32(grp1, CTRL_ATTR_MCAST_GRP_ID, 1);
  put_attr(grp1, CTRL_ATTR_MCAST_GRP_NAME, "config", 7);
  put_u32(grp2, CTRL_ATTR_MCAST_GRP_ID, 2);
  put_attr(grp2, CTRL_ATTR_MCAST_GRP_NAME, "mlme", 5);
  auto emit_group = [&](const std::vector<unsigned char>& inner) {
    struct nlattr outer {
      static_cast<unsigned short>(sizeof(struct nlattr) + inner.size()),
      static_cast<unsigned short>(CTRL_ATTR_MCAST_GROUPS)
    };
    const auto* ob = reinterpret_cast<const unsigned char*>(&outer);
    m.b.insert(m.b.end(), ob, ob + sizeof(outer));
    m.b.insert(m.b.end(), inner.begin(), inner.end());
    size_t pad = (4 - (inner.size() % 4)) % 4;
    for (size_t i = 0; i < pad; i++) m.b.push_back(0);
  };
  emit_group(grp1);
  emit_group(grp2);
  m.finalize();
  auto done = make_done(seq, pid);
  m.b.insert(m.b.end(), done.begin(), done.end());
  return std::move(m.b);
}

// Emit a nested attribute (list container) whose payload is the concatenation
// of the given child bytes. nl80211's nested attributes are NOT flagged with
// NLA_F_NESTED in the kernel, and the list entries carry real attribute ids.
std::vector<unsigned char> make_nested_attr(unsigned short type, const std::vector<unsigned char>& payload) {
  std::vector<unsigned char> b;
  struct nlattr hdr { static_cast<unsigned short>(sizeof(struct nlattr) + payload.size()), type };
  const auto* hb = reinterpret_cast<const unsigned char*>(&hdr);
  b.insert(b.end(), hb, hb + sizeof(hdr));
  b.insert(b.end(), payload.begin(), payload.end());
  size_t pad = (4 - (payload.size() % 4)) % 4;
  for (size_t i = 0; i < pad; i++) b.push_back(0);
  return b;
}

// one frequency entry (nested) with a real genl entry type (kernel scanner
// skips entries whose type > maxattr); FREQ + MAX_TX_POWER
std::vector<unsigned char> make_freq(uint32_t mhz) {
  std::vector<unsigned char> inner;
  put_u32(inner, NL80211_FREQUENCY_ATTR_FREQ, mhz);
  put_u32(inner, NL80211_FREQUENCY_ATTR_MAX_TX_POWER, 2000u);  // mBm
  return make_nested_attr(NL80211_FREQUENCY_ATTR_DFS_STATE, inner);
}

std::vector<unsigned char> make_band() {
  // freqs list
  std::vector<unsigned char> freqs;
  for (uint32_t mhz : {2412u, 2437u, 2462u}) freqs.insert(freqs.end(), make_freq(mhz).begin(), make_freq(mhz).end());
  std::vector<unsigned char> band_body = make_nested_attr(NL80211_BAND_ATTR_FREQS, freqs);
  uint16_t ht_capa = 0x3f;
  put_attr(band_body, NL80211_BAND_ATTR_HT_CAPA, &ht_capa, 2);
  put_u32(band_body, NL80211_BAND_ATTR_VHT_CAPA, 0);
  return make_nested_attr(NL80211_BAND_ATTR_HT_AMPDU_DENSITY, band_body);
}

// GET_WIPHY dump -> one phy with a 2GHz band
std::vector<unsigned char> make_phy_reply(uint32_t seq, uint32_t pid) {
  std::vector<unsigned char> bands_list;
  std::vector<unsigned char> band = make_band();
  bands_list.insert(bands_list.end(), band.begin(), band.end());
  std::vector<unsigned char> bands_attr = make_nested_attr(NL80211_ATTR_WIPHY_BANDS, bands_list);

  MsgBuilder m(kNl80211Family, NLM_F_MULTI, seq, pid, NL80211_CMD_NEW_WIPHY);
  put_u32(m.b, NL80211_ATTR_WIPHY, 0);
  put_attr(m.b, NL80211_ATTR_WIPHY_NAME, "phy0", 5);
  m.b.insert(m.b.end(), bands_attr.begin(), bands_attr.end());
  m.finalize();
  auto done = make_done(seq, pid);
  m.b.insert(m.b.end(), done.begin(), done.end());
  return std::move(m.b);
}

std::vector<unsigned char> make_empty_scan_reply(uint32_t seq, uint32_t pid) {
  MsgBuilder m(kNl80211Family, NLM_F_MULTI, seq, pid, NL80211_CMD_NEW_SCAN_RESULTS);
  put_u32(m.b, NL80211_ATTR_WIPHY, 0);
  m.finalize();
  auto done = make_done(seq, pid);
  m.b.insert(m.b.end(), done.begin(), done.end());
  return std::move(m.b);
}

// GET_INTERFACE dump -> one NEW_INTERFACE for the container's wlan0
std::vector<unsigned char> make_iface_reply(uint32_t seq, uint32_t pid) {
  unsigned ifindex = if_nametoindex("wlan0");
  if (ifindex == 0) ifindex = 2;
  unsigned char mac[6] = {0x02, 0x42, 0x42, 0x42, 0x42, 0x43};
  MsgBuilder m(kNl80211Family, NLM_F_MULTI, seq, pid, NL80211_CMD_NEW_INTERFACE);
  put_u32(m.b, NL80211_ATTR_IFINDEX, ifindex);
  put_u32(m.b, NL80211_ATTR_WIPHY, 0);
  put_attr(m.b, NL80211_ATTR_IFNAME, "wlan0", 6);
  put_attr(m.b, NL80211_ATTR_MAC, mac, 6);
  put_u32(m.b, NL80211_ATTR_IFTYPE, NL80211_IFTYPE_STATION);
  m.finalize();
  auto done = make_done(seq, pid);
  m.b.insert(m.b.end(), done.begin(), done.end());
  return std::move(m.b);
}

// classify a genl request -> canned reply (empty = pass through to kernel)
std::vector<unsigned char> reply_for(uint16_t kernel_dst, uint16_t family_hint,
                                     const struct nlmsghdr* nlh, size_t len, uint32_t pid) {
  // wificond leaves the destination pid empty; treat all genl traffic on
  // NETLINK_GENERIC sockets as nl80211 (this is the only genl family we use).
  (void)kernel_dst;
  uint16_t family = family_hint ? family_hint : kNl80211Family;
  if (family == 0) family = kNl80211Family;
  if (len < NLMSG_HDRLEN + GENL_HDRLEN) return {};
  const auto* gl = reinterpret_cast<const struct genlmsghdr*>(NLMSG_DATA(nlh));
  if (gl->cmd == CTRL_CMD_GETFAMILY) {
    size_t remaining = NLMSG_PAYLOAD(nlh, GENL_HDRLEN);
    auto* p = reinterpret_cast<unsigned char*>(NLMSG_DATA(const_cast<struct nlmsghdr*>(nlh))) +
              GENL_HDRLEN;
    for (auto* nla = reinterpret_cast<struct nlattr*>(p);
         remaining >= sizeof(struct nlattr) && nla->nla_len >= sizeof(struct nlattr) &&
         nla->nla_len <= remaining;
         nla = reinterpret_cast<struct nlattr*>(
             reinterpret_cast<unsigned char*>(nla) + ((nla->nla_len + 3) & ~3)),
        remaining -= (nla->nla_len + 3) & ~3) {
      if (nla->nla_type == CTRL_ATTR_FAMILY_NAME) {
        const char* name = reinterpret_cast<const char*>(
            reinterpret_cast<const unsigned char*>(nla) + sizeof(struct nlattr));
        if (strcmp(name, "nl80211") == 0) return make_family_reply(nlh->nlmsg_seq, pid);
        return {};
      }
    }
    return {};
  }
  // nl80211-family commands
  switch (gl->cmd) {
    case NL80211_CMD_GET_WIPHY:
      return make_phy_reply(nlh->nlmsg_seq, pid);
    case NL80211_CMD_GET_INTERFACE:
      return make_iface_reply(nlh->nlmsg_seq, pid);
    case NL80211_CMD_GET_PROTOCOL_FEATURES:
    case NL80211_CMD_NEW_INTERFACE:
    case NL80211_CMD_DEL_INTERFACE:
    case NL80211_CMD_NEW_STATION:
    case NL80211_CMD_DEL_STATION:
    case NL80211_CMD_SET_STATION:
    case NL80211_CMD_TRIGGER_SCAN:
      return make_ack(nlh->nlmsg_seq, pid);
    case NL80211_CMD_GET_SCAN:
      return make_empty_scan_reply(nlh->nlmsg_seq, pid);
    default:
      return {};
  }
}
}  // namespace

extern "C" ssize_t sendto(int fd, const void* buf, size_t len, int flags,
                          const struct sockaddr* dest, socklen_t dlen) {
  if (!real_sendto) real_sendto = (sendto_t)dlsym(RTLD_NEXT, "sendto");
  if (dest && dest->sa_family == AF_NETLINK &&
      len >= static_cast<ssize_t>(NLMSG_HDRLEN + GENL_HDRLEN)) {
    const auto* snl = reinterpret_cast<const struct sockaddr_nl*>(dest);
    const auto* nlh = static_cast<const struct nlmsghdr*>(buf);
    const auto* gl0 = reinterpret_cast<const struct genlmsghdr*>(NLMSG_DATA(nlh));
    SHLOG("sendto fd=%d nlmsg_type=%u cmd=%u seq=%u", fd, nlh->nlmsg_type, gl0->cmd,
          nlh->nlmsg_seq);
    std::vector<unsigned char> reply =
        reply_for(snl->nl_pid, nlh->nlmsg_type, nlh, static_cast<size_t>(len), snl->nl_pid);
    if (!reply.empty()) {
      std::lock_guard<std::mutex> lk(g_mu);
      g_replies[fd].push_back(Reply{std::move(reply), 0});
      return static_cast<ssize_t>(len);
    }
  }
  return real_sendto(fd, buf, len, flags, dest, dlen);
}

// Android 12 wificond uses send() on the connected netlink socket, while
// Android 13 uses sendto(); handle both.
extern "C" ssize_t send(int fd, const void* buf, size_t len, int flags) {
  using send_t = ssize_t (*)(int, const void*, size_t, int);
  static send_t real_send = nullptr;
  if (!real_send) real_send = (send_t)dlsym(RTLD_NEXT, "send");
  if (len >= static_cast<size_t>(NLMSG_HDRLEN + GENL_HDRLEN)) {
    const auto* nlh = static_cast<const struct nlmsghdr*>(buf);
    const auto* gl0 = reinterpret_cast<const struct genlmsghdr*>(NLMSG_DATA(nlh));
    SHLOG("send fd=%d nlmsg_type=%u cmd=%u seq=%u", fd, nlh->nlmsg_type, gl0->cmd,
          nlh->nlmsg_seq);
    std::vector<unsigned char> reply =
        reply_for(0, nlh->nlmsg_type, nlh, static_cast<size_t>(len), 0);
    if (!reply.empty()) {
      std::lock_guard<std::mutex> lk(g_mu);
      g_replies[fd].push_back(Reply{std::move(reply), 0});
      return static_cast<ssize_t>(len);
    }
  }
  return real_send(fd, buf, len, flags);
}

extern "C" ssize_t read(int fd, void* buf, size_t count) {
  if (!real_read) real_read = (read_t)dlsym(RTLD_NEXT, "read");
  {
    std::lock_guard<std::mutex> lk(g_mu);
    auto it = g_replies.find(fd);
    if (it != g_replies.end() && !it->second.empty()) {
      Reply& r = it->second.front();
      size_t n = r.data.size() - r.off < static_cast<size_t>(count) ? r.data.size() - r.off
                                                                    : static_cast<size_t>(count);
      memcpy(buf, r.data.data() + r.off, n);
      r.off += n;
      if (r.off >= r.data.size()) it->second.pop_front();
      return static_cast<ssize_t>(n);
    }
  }
  return real_read(fd, buf, count);
}

extern "C" int poll(struct pollfd* fds, nfds_t nfds, int timeout) {
  if (!real_poll) real_poll = (poll_t)dlsym(RTLD_NEXT, "poll");
  {
    std::lock_guard<std::mutex> lk(g_mu);
    bool any_ready = false;
    for (nfds_t i = 0; i < nfds; i++) {
      auto it = g_replies.find(fds[i].fd);
      if (it != g_replies.end() && !it->second.empty()) any_ready = true;
    }
    if (any_ready) {
      int ready = 0;
      for (nfds_t i = 0; i < nfds; i++) {
        auto it = g_replies.find(fds[i].fd);
        if (it != g_replies.end() && !it->second.empty()) {
          fds[i].revents |= POLLIN;
          ready++;
        }
      }
      real_poll(fds, nfds, 0);  // merge any real kernel events
      return ready;
    }
  }
  return real_poll(fds, nfds, timeout);
}
