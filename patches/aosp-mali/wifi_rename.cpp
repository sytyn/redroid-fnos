// Device-specific iface plumbing for the container stub WiFi vendor HAL.
// The redroid kernel has no dummy/nl80211 interface, so we expose the
// container's eth0 to the framework under the name wlan0: at HAL initialize
// time we move eth0 into a private network namespace and create a macvlan
// named wlan0 in the original namespace? Containers lack permission for that.
//
// Simplest workable trick used here: RENAME the existing eth0 to wlan0 inside
// the HAL process' view is impossible without netns. Instead the framework's
// name check ("Unknown iface name") happens in the service process against
// the *host-visible* names; therefore the rename must happen system-wide.
// This file provides a tiny helper invoked from the init rc (see mali.mk):
// `wifi_rename wlan0` performs SIOCSIFNAME from whatever namespace the caller
// lives in (init runs in the container namespace) and is also callable at
// boot via redroid-mock.rc (on property:wifi.interface=wlan0 ...).
#include <cstring>
#include <cstdio>
#include <net/if.h>
#include <sys/ioctl.h>
#include <unistd.h>

int main(int argc, char** argv) {
  const char* from = argc > 1 ? argv[1] : "eth0";
  const char* to = argc > 2 ? argv[2] : "wlan0";
  int sock = socket(AF_INET, SOCK_DGRAM | SOCK_CLOEXEC, 0);
  if (sock < 0) return 1;
  struct ifreq ifr;
  memset(&ifr, 0, sizeof(ifr));
  strncpy(ifr.ifr_name, from, IFNAMSIZ - 1);
  int rc = ioctl(sock, SIOCGIFFLAGS, &ifr);
  if (rc != 0) { close(sock); return 2; }
  // must be down to rename
  ifr.ifr_flags &= ~IFF_UP;
  if (ioctl(sock, SIOCSIFFLAGS, &ifr) != 0) { close(sock); return 3; }
  struct ifreq set;
  memset(&set, 0, sizeof(set));
  strncpy(set.ifr_name, from, IFNAMSIZ - 1);
  strncpy(set.ifr_newname, to, IFNAMSIZ - 1);
  if (ioctl(sock, SIOCSIFNAME, &set) != 0) { close(sock); return 4; }
  memset(&ifr, 0, sizeof(ifr));
  strncpy(ifr.ifr_name, to, IFNAMSIZ - 1);
  if (ioctl(sock, SIOCGIFFLAGS, &ifr) == 0) {
    ifr.ifr_flags |= IFF_UP | IFF_RUNNING;
    ioctl(sock, SIOCSIFFLAGS, &ifr);
  }
  close(sock);
  printf("renamed %s -> %s\n", from, to);
  return 0;
}
