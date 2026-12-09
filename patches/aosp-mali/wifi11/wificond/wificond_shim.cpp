// LD_PRELOAD shim for wificond and wpa_supplicant in containers without
// cfg80211 (redroid).
//
// In the redroid container the kernel never answers nl80211 lookups (family
// dump / wiphy dump time out), so wificond and wpa_supplicant fail to start
// and the framework reports "Wi-Fi is disabled".
//
// Strategy: when we recognize a generic-netlink request we can fake (family
// lookup for nl80211, wiphy dump, iface/station/key/scan ops), we do NOT touch
// the kernel at all. The kernel would only stay silent or return ENOENT, and
// either path costs a 4-second poll timeout that breaks the framework's
// startup flow. Instead we answer immediately from the shim on the same fd.
//
// wificond uses send()/sendto() + poll()/read(); wpa_supplicant's libnl uses
// sendmsg() + poll()/recvmsg(), so both families of calls are interposed.
//
// Canned replies:
//   - CTRL_CMD_GETFAMILY("nl80211") -> NEWFAMILY(id 27, mcast groups), DONE
//   - GET_WIPHY dump                -> NEW_WIPHY(phy0), DONE
//   - GET_PROTOCOL_FEATURES         -> reply with NL80211_ATTR_PROTOCOL_FEATURES
//   - GET_INTERFACE dump            -> NEW_INTERFACE(wlan0), DONE
//   - NEW/DEL/GET_INTERFACE, NEW/DEL/SET_STATION, TRIGGER_SCAN,
//     SET_INTERFACE/WIPHY/REG, keys, connect/disconnect -> ACK (error 0)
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
#include <sys/select.h>
#include <net/if.h>
#include <unistd.h>

#include <algorithm>
#include <deque>
#include <map>
#include <mutex>
#include <string>
#include <vector>

namespace {
constexpr uint16_t kNl80211Family = 27;
constexpr size_t kMinGenlMsg = NLMSG_HDRLEN + GENL_HDRLEN;
constexpr size_t kMaxGenlMsg = 64 * 1024;

#include <android/log.h>
#define SHLOG(...) __android_log_print(ANDROID_LOG_INFO, "wifishim", __VA_ARGS__)

std::mutex g_mu;
struct Reply {
  std::vector<unsigned char> data;
  size_t off = 0;
};
std::map<int, std::deque<Reply>> g_replies;

// ---- socket classification -------------------------------------------------
bool is_genl_socket(int fd) {
  int domain = 0;
  socklen_t len = sizeof(domain);
  if (getsockopt(fd, SOL_SOCKET, SO_DOMAIN, &domain, &len) != 0) return false;
  if (domain != AF_NETLINK) return false;
  int proto = 0;
  len = sizeof(proto);
  if (getsockopt(fd, SOL_SOCKET, SO_PROTOCOL, &proto, &len) != 0) return false;
  return proto == NETLINK_GENERIC;
}

uint32_t local_pid(int fd) {
  struct sockaddr_nl sa {};
  socklen_t len = sizeof(sa);
  if (getsockname(fd, reinterpret_cast<struct sockaddr*>(&sa), &len) == 0) {
    return sa.nl_pid;
  }
  return 0;
}

void enqueue_reply(int fd, std::vector<unsigned char>&& data) {
  std::lock_guard<std::mutex> lk(g_mu);
  g_replies[fd].push_back(Reply{std::move(data), 0});
}

bool have_replies(int fd) {
  std::lock_guard<std::mutex> lk(g_mu);
  auto it = g_replies.find(fd);
  return it != g_replies.end() && !it->second.empty();
}

// Returns bytes copied, or -1 when there is no canned reply queued.
ssize_t take_reply(int fd, void* buf, size_t count) {
  std::lock_guard<std::mutex> lk(g_mu);
  auto it = g_replies.find(fd);
  if (it == g_replies.end() || it->second.empty()) return -1;
  Reply& r = it->second.front();
  size_t avail = r.data.size() - r.off;
  size_t n = std::min(avail, count);
  memcpy(buf, r.data.data() + r.off, n);
  r.off += n;
  if (r.off >= r.data.size()) it->second.pop_front();
  return static_cast<ssize_t>(n);
}

// Peek at the front reply without consuming it.  libnl probes the datagram
// size with recvmsg(MSG_PEEK|MSG_TRUNC) before doing the real read.
bool peek_reply(int fd, void* buf, size_t count, size_t* full_len) {
  std::lock_guard<std::mutex> lk(g_mu);
  auto it = g_replies.find(fd);
  if (it == g_replies.end() || it->second.empty()) return false;
  const Reply& r = it->second.front();
  size_t avail = r.data.size() - r.off;
  size_t n = std::min(avail, count);
  memcpy(buf, r.data.data() + r.off, n);
  *full_len = avail;
  return true;
}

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

// Emit a nested attribute (list container) whose payload is the concatenation
// of the given child bytes. nl80211's nested attributes are NOT flagged with
// NLA_F_NESTED in the kernel, and wificond compares the raw nla_type, so the
// plain attribute id is what both wificond and libnl expect here.
std::vector<unsigned char> make_nested_attr(unsigned short type,
                                            const std::vector<unsigned char>& payload) {
  std::vector<unsigned char> b;
  struct nlattr hdr { static_cast<unsigned short>(sizeof(struct nlattr) + payload.size()), type };
  const auto* hb = reinterpret_cast<const unsigned char*>(&hdr);
  b.insert(b.end(), hb, hb + sizeof(hdr));
  b.insert(b.end(), payload.begin(), payload.end());
  size_t pad = (4 - (payload.size() % 4)) % 4;
  for (size_t i = 0; i < pad; i++) b.push_back(0);
  return b;
}

std::vector<unsigned char> make_group(int index, const char* name) {
  std::vector<unsigned char> inner;
  put_attr(inner, CTRL_ATTR_MCAST_GRP_NAME, name, strlen(name) + 1);
  put_u32(inner, CTRL_ATTR_MCAST_GRP_ID, static_cast<uint32_t>(index));
  return make_nested_attr(static_cast<unsigned short>(index), inner);
}

std::vector<unsigned char> make_family_reply(uint32_t seq, uint32_t pid, bool multi) {
  MsgBuilder m(GENL_ID_CTRL, multi ? NLM_F_MULTI : 0, seq, pid, CTRL_CMD_NEWFAMILY);
  put_u16(m.b, CTRL_ATTR_FAMILY_ID, kNl80211Family);
  put_attr(m.b, CTRL_ATTR_FAMILY_NAME, "nl80211", 8);
  put_u32(m.b, CTRL_ATTR_VERSION, 0);
  put_u32(m.b, CTRL_ATTR_HDRSIZE, 0);
  put_u32(m.b, CTRL_ATTR_MAXATTR, 0);

  std::vector<unsigned char> groups;
  auto add_group = [&](int index, const char* name) {
    auto g = make_group(index, name);
    groups.insert(groups.end(), g.begin(), g.end());
  };
  add_group(1, "config");
  add_group(2, "scan");
  add_group(3, "regulatory");
  add_group(4, "mlme");
  add_group(5, "vendor");
  auto groups_attr = make_nested_attr(CTRL_ATTR_MCAST_GROUPS, groups);
  m.b.insert(m.b.end(), groups_attr.begin(), groups_attr.end());

  m.finalize();
  if (multi) {
    auto done = make_done(seq, pid);
    m.b.insert(m.b.end(), done.begin(), done.end());
  }
  return m.b;
}

// one frequency entry (nested) with a real genl entry type (kernel scanner
// skips entries whose type > maxattr); FREQ + MAX_TX_POWER
std::vector<unsigned char> make_freq(uint32_t mhz) {
  std::vector<unsigned char> inner;
  put_u32(inner, NL80211_FREQUENCY_ATTR_FREQ, mhz);
  put_u32(inner, NL80211_FREQUENCY_ATTR_MAX_TX_POWER, 2000u);  // mBm
  // The kernel uses a nested entry type here (wificond's test uses 1), not a
  // FK attribute id.  Android 12's parser rejects the old high-id trick.
  return make_nested_attr(1, inner);
}

std::vector<unsigned char> make_band() {
  // freqs list
  std::vector<unsigned char> freqs;
  for (uint32_t mhz : {2412u, 2437u, 2462u}) {
    auto freq = make_freq(mhz);
    freqs.insert(freqs.end(), freq.begin(), freq.end());
  }
  std::vector<unsigned char> band_body = make_nested_attr(NL80211_BAND_ATTR_FREQS, freqs);
  uint16_t ht_capa = 0x3f;
  put_attr(band_body, NL80211_BAND_ATTR_HT_CAPA, &ht_capa, 2);
  put_u32(band_body, NL80211_BAND_ATTR_VHT_CAPA, 0);
  return make_nested_attr(1, band_body);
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

  // Android 12 wificond's ParseWiphyInfoFromPacket requires these caps and
  // feature flags; without them WiFi stays "disabled" after the self-recovery.
  uint8_t v8 = 4;
  put_attr(m.b, NL80211_ATTR_MAX_NUM_SCAN_SSIDS, &v8, sizeof(v8));
  v8 = 4;
  put_attr(m.b, NL80211_ATTR_MAX_NUM_SCHED_SCAN_SSIDS, &v8, sizeof(v8));
  v8 = 8;
  put_attr(m.b, NL80211_ATTR_MAX_MATCH_SETS, &v8, sizeof(v8));
  uint16_t max_ie = 2304;
  put_attr(m.b, NL80211_ATTR_MAX_SCAN_IE_LEN, &max_ie, sizeof(max_ie));
  put_u32(m.b, NL80211_ATTR_FEATURE_FLAGS, 0);

  // wpa_supplicant's wiphy_info_supp_cmds() decides whether the driver can
  // connect at all from this list; without it init fails with "Driver does
  // not support authentication/association or connect commands".
  std::vector<unsigned char> cmds;
  uint16_t cmd_index = 0;
  for (uint32_t cmd : {static_cast<uint32_t>(NL80211_CMD_AUTHENTICATE),
                       static_cast<uint32_t>(NL80211_CMD_CONNECT),
                       static_cast<uint32_t>(NL80211_CMD_TRIGGER_SCAN),
                       static_cast<uint32_t>(NL80211_CMD_START_SCHED_SCAN)}) {
    put_u32(cmds, cmd_index++, cmd);
  }
  auto cmds_attr = make_nested_attr(NL80211_ATTR_SUPPORTED_COMMANDS, cmds);
  m.b.insert(m.b.end(), cmds_attr.begin(), cmds_attr.end());

  m.finalize();
  auto done = make_done(seq, pid);
  m.b.insert(m.b.end(), done.begin(), done.end());
  return m.b;
}

std::vector<unsigned char> make_empty_scan_reply(uint32_t seq, uint32_t pid) {
  MsgBuilder m(kNl80211Family, NLM_F_MULTI, seq, pid, NL80211_CMD_NEW_SCAN_RESULTS);
  put_u32(m.b, NL80211_ATTR_WIPHY, 0);
  m.finalize();
  auto done = make_done(seq, pid);
  m.b.insert(m.b.end(), done.begin(), done.end());
  return m.b;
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
  return m.b;
}

std::vector<unsigned char> make_protocol_features_reply(uint32_t seq, uint32_t pid) {
  MsgBuilder m(kNl80211Family, 0, seq, pid, NL80211_CMD_GET_PROTOCOL_FEATURES);
  // No NL80211_PROTOCOL_FEATURE_SPLIT_WIPHY_DUMP: our wiphy dump is a single
  // message, which is also what wificond's non-split path expects.
  put_u32(m.b, NL80211_ATTR_PROTOCOL_FEATURES, 0);
  m.finalize();
  return m.b;
}

// ACK for a normal request, DONE for a dump request (dump callers wait for
// NLMSG_DONE rather than an ACK).
std::vector<unsigned char> make_completion(const struct nlmsghdr* nlh, uint32_t pid) {
  if (nlh->nlmsg_flags & NLM_F_DUMP) return make_done(nlh->nlmsg_seq, pid);
  return make_ack(nlh->nlmsg_seq, pid);
}

// classify a genl request -> canned reply (empty = pass through to kernel).
// want_ack is set when the caller asked for NLM_F_ACK and libnl will issue a
// separate nl_wait_for_ack() after the data message.
std::vector<unsigned char> reply_for(uint16_t family_hint, const struct nlmsghdr* nlh,
                                     size_t len, uint32_t pid, bool* want_ack) {
  if (want_ack) *want_ack = false;
  if (len < kMinGenlMsg) return {};
  const auto* gl = reinterpret_cast<const struct genlmsghdr*>(NLMSG_DATA(nlh));
  if (gl->cmd == CTRL_CMD_GETFAMILY) {
    size_t remaining = NLMSG_PAYLOAD(nlh, GENL_HDRLEN);
    auto* p = reinterpret_cast<unsigned char*>(NLMSG_DATA(const_cast<struct nlmsghdr*>(nlh))) +
              GENL_HDRLEN;
    bool want_nl80211 = true;
    for (auto* nla = reinterpret_cast<struct nlattr*>(p);
         remaining >= sizeof(struct nlattr) && nla->nla_len >= sizeof(struct nlattr) &&
         nla->nla_len <= remaining;
         nla = reinterpret_cast<struct nlattr*>(
             reinterpret_cast<unsigned char*>(nla) + ((nla->nla_len + 3) & ~3)),
        remaining -= (nla->nla_len + 3) & ~3) {
      if (nla->nla_type == CTRL_ATTR_FAMILY_NAME) {
        const char* name = reinterpret_cast<const char*>(
            reinterpret_cast<const unsigned char*>(nla) + sizeof(struct nlattr));
        SHLOG("getfamily name=%s", name);
        want_nl80211 = strcmp(name, "nl80211") == 0;
        break;
      }
    }
    // A dump without CTRL_ATTR_FAMILY_NAME lists all families.  libnl uses
    // that to build its controller cache, and the container's kernel never
    // answers it, so reply with just nl80211 instead.
    if (want_nl80211) {
      // libnl's named lookup requests NLM_F_ACK: the kernel sends a single
      // NEWFAMILY and then a separate ACK, and libnl stops at NEWFAMILY and
      // calls nl_wait_for_ack() next.  wificond does not set NLM_F_ACK and
      // expects a multipart reply terminated by DONE.
      if (want_ack && (nlh->nlmsg_flags & NLM_F_ACK)) {
        *want_ack = true;
        return make_family_reply(nlh->nlmsg_seq, pid, false);
      }
      return make_family_reply(nlh->nlmsg_seq, pid, true);
    }
    return {};
  }
  // Only handle requests that belong to the nl80211 family (or an unresolved
  // family id, as wificond sends before it knows the real number).
  if (family_hint != 0 && family_hint != kNl80211Family && family_hint != GENL_ID_CTRL) {
    return {};
  }
  switch (gl->cmd) {
    case NL80211_CMD_GET_WIPHY:
      return make_phy_reply(nlh->nlmsg_seq, pid);
    case NL80211_CMD_GET_INTERFACE:
      return make_iface_reply(nlh->nlmsg_seq, pid);
    case NL80211_CMD_GET_PROTOCOL_FEATURES:
      // Non-dump data reply: libnl's send_and_recv() waits for the following
      // ACK (the kernel sends data + ACK for NLM_F_ACK requests).
      if (want_ack && (nlh->nlmsg_flags & NLM_F_ACK)) *want_ack = true;
      return make_protocol_features_reply(nlh->nlmsg_seq, pid);
    case NL80211_CMD_NEW_INTERFACE:
    case NL80211_CMD_DEL_INTERFACE:
    case NL80211_CMD_SET_INTERFACE:
    case NL80211_CMD_SET_WIPHY:
    case NL80211_CMD_NEW_STATION:
    case NL80211_CMD_DEL_STATION:
    case NL80211_CMD_SET_STATION:
    case NL80211_CMD_TRIGGER_SCAN:
    case NL80211_CMD_REGISTER_FRAME:
    case NL80211_CMD_SET_KEY:
    case NL80211_CMD_NEW_KEY:
    case NL80211_CMD_DEL_KEY:
    case NL80211_CMD_CONNECT:
    case NL80211_CMD_DISCONNECT:
    case NL80211_CMD_AUTHENTICATE:
    case NL80211_CMD_ASSOCIATE:
    case NL80211_CMD_DEAUTHENTICATE:
    case NL80211_CMD_DISASSOCIATE:
      return make_completion(nlh, pid);
    case NL80211_CMD_GET_SCAN:
      return make_empty_scan_reply(nlh->nlmsg_seq, pid);
    default:
      // Never pass an nl80211 command through to the kernel: this container's
      // netns has no cfg80211 family, so the request would just block until
      // the caller's timeout and stall wpa_supplicant/wificond startup.
      SHLOG("unhandled cmd=%u flags=0x%x", gl->cmd, nlh->nlmsg_flags);
      return make_completion(nlh, pid);
  }
}
}  // namespace

extern "C" ssize_t sendto(int fd, const void* buf, size_t len, int flags,
                          const struct sockaddr* dest, socklen_t dlen) {
  using fn_t = ssize_t (*)(int, const void*, size_t, int, const struct sockaddr*, socklen_t);
  static fn_t real = nullptr;
  if (!real) real = reinterpret_cast<fn_t>(dlsym(RTLD_NEXT, "sendto"));
  if (is_genl_socket(fd) && len >= kMinGenlMsg && len <= kMaxGenlMsg) {
    const auto* nlh = static_cast<const struct nlmsghdr*>(buf);
    uint32_t pid = local_pid(fd);
    bool want_ack = false;
    auto reply = reply_for(nlh->nlmsg_type, nlh, static_cast<size_t>(len), pid, &want_ack);
    if (!reply.empty()) {
      enqueue_reply(fd, std::move(reply));
      if (want_ack) enqueue_reply(fd, make_ack(nlh->nlmsg_seq, pid));
      return static_cast<ssize_t>(len);
    }
  }
  return real(fd, buf, len, flags, dest, dlen);
}

// Android 12 wificond uses send() on the connected netlink socket, while
// Android 13 uses sendto(); handle both.
extern "C" ssize_t send(int fd, const void* buf, size_t len, int flags) {
  using fn_t = ssize_t (*)(int, const void*, size_t, int);
  static fn_t real = nullptr;
  if (!real) real = reinterpret_cast<fn_t>(dlsym(RTLD_NEXT, "send"));
  if (is_genl_socket(fd) && len >= kMinGenlMsg && len <= kMaxGenlMsg) {
    const auto* nlh = static_cast<const struct nlmsghdr*>(buf);
    uint32_t pid = local_pid(fd);
    bool want_ack = false;
    auto reply = reply_for(nlh->nlmsg_type, nlh, static_cast<size_t>(len), pid, &want_ack);
    if (!reply.empty()) {
      enqueue_reply(fd, std::move(reply));
      if (want_ack) enqueue_reply(fd, make_ack(nlh->nlmsg_seq, pid));
      return static_cast<ssize_t>(len);
    }
  }
  return real(fd, buf, len, flags);
}

// wpa_supplicant's libnl sends iovec-based messages through sendmsg().
extern "C" ssize_t sendmsg(int fd, const struct msghdr* msg, int flags) {
  using fn_t = ssize_t (*)(int, const struct msghdr*, int);
  static fn_t real = nullptr;
  if (!real) real = reinterpret_cast<fn_t>(dlsym(RTLD_NEXT, "sendmsg"));
  if (is_genl_socket(fd) && msg && msg->msg_iov && msg->msg_iovlen > 0) {
    size_t total = 0;
    for (size_t i = 0; i < msg->msg_iovlen; i++) total += msg->msg_iov[i].iov_len;
    if (total >= kMinGenlMsg && total <= kMaxGenlMsg) {
      std::vector<unsigned char> buf(total);
      size_t off = 0;
      for (size_t i = 0; i < msg->msg_iovlen; i++) {
        memcpy(buf.data() + off, msg->msg_iov[i].iov_base, msg->msg_iov[i].iov_len);
        off += msg->msg_iov[i].iov_len;
      }
      const auto* nlh = reinterpret_cast<const struct nlmsghdr*>(buf.data());
      uint32_t pid = local_pid(fd);
      bool want_ack = false;
      auto reply = reply_for(nlh->nlmsg_type, nlh, total, pid, &want_ack);
      if (!reply.empty()) {
        enqueue_reply(fd, std::move(reply));
        if (want_ack) enqueue_reply(fd, make_ack(nlh->nlmsg_seq, pid));
        return static_cast<ssize_t>(total);
      }
    }
  }
  return real(fd, msg, flags);
}

extern "C" ssize_t read(int fd, void* buf, size_t count) {
  using fn_t = ssize_t (*)(int, void*, size_t);
  static fn_t real = nullptr;
  if (!real) real = reinterpret_cast<fn_t>(dlsym(RTLD_NEXT, "read"));
  if (is_genl_socket(fd)) {
    ssize_t n = take_reply(fd, buf, count);
    if (n >= 0) return n;
  }
  return real(fd, buf, count);
}

extern "C" ssize_t recv(int fd, void* buf, size_t len, int flags) {
  using fn_t = ssize_t (*)(int, void*, size_t, int);
  static fn_t real = nullptr;
  if (!real) real = reinterpret_cast<fn_t>(dlsym(RTLD_NEXT, "recv"));
  if (!(flags & MSG_PEEK) && is_genl_socket(fd)) {
    ssize_t n = take_reply(fd, buf, len);
    if (n >= 0) return n;
  }
  return real(fd, buf, len, flags);
}

extern "C" ssize_t recvfrom(int fd, void* buf, size_t len, int flags,
                            struct sockaddr* src, socklen_t* addrlen) {
  using fn_t = ssize_t (*)(int, void*, size_t, int, struct sockaddr*, socklen_t*);
  static fn_t real = nullptr;
  if (!real) real = reinterpret_cast<fn_t>(dlsym(RTLD_NEXT, "recvfrom"));
  if (!(flags & MSG_PEEK) && is_genl_socket(fd)) {
    ssize_t n = take_reply(fd, buf, len);
    if (n >= 0) {
      if (addrlen) *addrlen = 0;
      return n;
    }
  }
  return real(fd, buf, len, flags, src, addrlen);
}

// libnl (wpa_supplicant) receives with recvmsg().
extern "C" ssize_t recvmsg(int fd, struct msghdr* msg, int flags) {
  using fn_t = ssize_t (*)(int, struct msghdr*, int);
  static fn_t real = nullptr;
  if (!real) real = reinterpret_cast<fn_t>(dlsym(RTLD_NEXT, "recvmsg"));
  int domain = -1, proto = -1;
  socklen_t slen = sizeof(domain);
  getsockopt(fd, SOL_SOCKET, SO_DOMAIN, &domain, &slen);
  slen = sizeof(proto);
  getsockopt(fd, SOL_SOCKET, SO_PROTOCOL, &proto, &slen);
  if (domain == AF_NETLINK && proto == NETLINK_GENERIC && msg && msg->msg_iov) {
    bool peek = (flags & MSG_PEEK) != 0;
    if (msg->msg_name && msg->msg_namelen >= sizeof(struct sockaddr_nl)) {
      auto* snl = static_cast<struct sockaddr_nl*>(msg->msg_name);
      memset(snl, 0, sizeof(*snl));
      snl->nl_family = AF_NETLINK;
      msg->msg_namelen = sizeof(*snl);
    }
    msg->msg_flags = 0;
    msg->msg_controllen = 0;
    size_t cap = 0;
    for (size_t i = 0; i < msg->msg_iovlen; i++) cap += msg->msg_iov[i].iov_len;
    if (cap > 0) {
      std::vector<unsigned char> tmp(cap);
      ssize_t n = -1;
      if (peek) {
        size_t full = 0;
        if (peek_reply(fd, tmp.data(), cap, &full)) {
          if (cap < full) msg->msg_flags = MSG_TRUNC;
          n = static_cast<ssize_t>(full);
        }
      } else {
        n = take_reply(fd, tmp.data(), cap);
      }
      if (n >= 0) {
        size_t copy = std::min(cap, static_cast<size_t>(n));
        size_t off = 0;
        for (size_t i = 0; i < msg->msg_iovlen && off < copy; i++) {
          size_t c = std::min(msg->msg_iov[i].iov_len, copy - off);
          memcpy(msg->msg_iov[i].iov_base, tmp.data() + off, c);
          off += c;
        }
        return n;
      }
    }
  }
  return real(fd, msg, flags);
}

// wificond subscribes to nl80211 multicast groups after resolving the family.
// The real kernel rejects the fake group ids because cfg80211 is absent in the
// container netns; pretend the subscription succeeded.
extern "C" int setsockopt(int fd, int level, int optname, const void* optval,
                          socklen_t optlen) {
  using fn_t = int (*)(int, int, int, const void*, socklen_t);
  static fn_t real = nullptr;
  if (!real) real = reinterpret_cast<fn_t>(dlsym(RTLD_NEXT, "setsockopt"));
  if (level == SOL_NETLINK && optname == NETLINK_ADD_MEMBERSHIP && is_genl_socket(fd)) {
    return 0;
  }
  return real(fd, level, optname, optval, optlen);
}

// wpa_supplicant's eloop (CONFIG_ELOOP=eloop) waits in select(), so a canned
// reply has to show up there too or the libnl caller blocks forever even
// though recvmsg() would have data.
extern "C" int select(int nfds, fd_set* readfds, fd_set* writefds, fd_set* exceptfds,
                      struct timeval* timeout) {
  using fn_t = int (*)(int, fd_set*, fd_set*, fd_set*, struct timeval*);
  static fn_t real = nullptr;
  if (!real) real = reinterpret_cast<fn_t>(dlsym(RTLD_NEXT, "select"));
  int limit = nfds > FD_SETSIZE ? FD_SETSIZE : nfds;
  fd_set orig;
  bool have_orig = false;
  bool canned = false;
  if (readfds) {
    memcpy(&orig, readfds, sizeof(fd_set));
    have_orig = true;
    for (int fd = 0; fd < limit; fd++) {
      if (FD_ISSET(fd, readfds) && have_replies(fd)) {
        canned = true;
        break;
      }
    }
  }
  if (!canned) return real(nfds, readfds, writefds, exceptfds, timeout);
  struct timeval zero {};
  int count = real(nfds, readfds, writefds, exceptfds, &zero);
  if (have_orig) {
    for (int fd = 0; fd < limit; fd++) {
      if (FD_ISSET(fd, &orig) && have_replies(fd)) {
        if (!FD_ISSET(fd, readfds)) {
          FD_SET(fd, readfds);
          count++;
        }
      }
    }
  }
  return count;
}

extern "C" int pselect(int nfds, fd_set* readfds, fd_set* writefds, fd_set* exceptfds,
                       const struct timespec* timeout, const sigset_t* sigmask) {
  using fn_t = int (*)(int, fd_set*, fd_set*, fd_set*, const struct timespec*, const sigset_t*);
  static fn_t real = nullptr;
  if (!real) real = reinterpret_cast<fn_t>(dlsym(RTLD_NEXT, "pselect"));
  int limit = nfds > FD_SETSIZE ? FD_SETSIZE : nfds;
  fd_set orig;
  bool have_orig = false;
  bool canned = false;
  if (readfds) {
    memcpy(&orig, readfds, sizeof(fd_set));
    have_orig = true;
    for (int fd = 0; fd < limit; fd++) {
      if (FD_ISSET(fd, readfds) && have_replies(fd)) {
        canned = true;
        break;
      }
    }
  }
  if (!canned) return real(nfds, readfds, writefds, exceptfds, timeout, sigmask);
  struct timespec zero {};
  int count = real(nfds, readfds, writefds, exceptfds, &zero, sigmask);
  if (have_orig) {
    for (int fd = 0; fd < limit; fd++) {
      if (FD_ISSET(fd, &orig) && have_replies(fd)) {
        if (!FD_ISSET(fd, readfds)) {
          FD_SET(fd, readfds);
          count++;
        }
      }
    }
  }
  return count;
}

extern "C" int poll(struct pollfd* fds, nfds_t nfds, int timeout) {
  using fn_t = int (*)(struct pollfd*, nfds_t, int);
  static fn_t real = nullptr;
  if (!real) real = reinterpret_cast<fn_t>(dlsym(RTLD_NEXT, "poll"));
  bool canned = false;
  for (nfds_t i = 0; i < nfds; i++) {
    if (fds[i].fd >= 0 && have_replies(fds[i].fd)) {
      canned = true;
      break;
    }
  }
  // If a canned reply is queued we must not block; still let the real poll
  // report any kernel events that are already pending.
  int ready = real(fds, nfds, canned ? 0 : timeout);
  if (canned) {
    ready = 0;
    for (nfds_t i = 0; i < nfds; i++) {
      if (fds[i].fd >= 0 && have_replies(fds[i].fd)) fds[i].revents |= POLLIN;
      if (fds[i].revents) ready++;
    }
  }
  return ready;
}
