#!/bin/sh
# gloma installer for OpenBSD. Run as root from the gloma folder:
#   doas sh install.sh <contact-email> [guest-password]
#
# Safe to run again to update: programs and configs are replaced, services
# restarted. The guest password is only changed if you pass one (or on the
# very first install, where it defaults to "gloma"). Onion key, key users,
# chat history and reports are never touched.
set -eu

CONTACT=${1:-}
GUEST_PASS=${2:-}

die() { echo "install: $*" >&2; exit 1; }
step() { echo "==> $*"; }

[ "$(uname -s)" = OpenBSD ] || die "this installer is for OpenBSD"
[ "$(id -u)" -eq 0 ] || die "run as root: doas sh install.sh <contact-email> [guest-password]"
[ -n "$CONTACT" ] || die "usage: doas sh install.sh <contact-email> [guest-password]"
printf '%s\n' "$CONTACT" | grep -Eq '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+$' \
    || die "contact does not look like an e-mail address"
for f in glomad gloma-client glomactl rc.glomad sshd_config_gloma login.conf.gloma; do
	[ -f "$f" ] || die "missing file $f - run from inside the gloma folder"
done

step "checking packages"
[ -x /usr/local/bin/python3 ] || die "Python 3 missing. Install it first: pkg_add python (choose 3.x)"
/usr/local/bin/python3 -c 'import curses, ctypes' \
    || die "Python 3 lacks curses or ctypes"
[ -x /usr/local/bin/tor ] || pkg_add tor

step "users and groups"
getent group gloma >/dev/null || groupadd gloma
id _gloma >/dev/null 2>&1 || \
    useradd -s /sbin/nologin -d /var/empty -L daemon -c "gloma hub" _gloma
grep -qx /usr/local/bin/gloma-client /etc/shells || \
    echo /usr/local/bin/gloma-client >> /etc/shells

step "login class (resource limits, no core dumps)"
install -d -o root -g wheel -m 755 /etc/login.conf.d
install -o root -g wheel -m 644 login.conf.gloma /etc/login.conf.d/gloma
[ ! -f /etc/login.conf.db ] || cap_mkdb /etc/login.conf

step "programs"
install -o root -g wheel -m 555 gloma-client /usr/local/bin/gloma-client
install -o root -g wheel -m 555 glomad /usr/local/libexec/glomad
install -o root -g wheel -m 500 glomactl /usr/local/sbin/glomactl
install -o root -g wheel -m 555 rc.glomad /etc/rc.d/glomad

if ! id gloma >/dev/null 2>&1; then
	useradd -g gloma -L gloma -s /usr/local/bin/gloma-client -d /var/empty -c "gloma guest" gloma
	GUEST_PASS=${GUEST_PASS:-gloma}
fi
if [ -n "$GUEST_PASS" ]; then
	usermod -L gloma -p "$(encrypt "$GUEST_PASS")" gloma
	PASS_INFO="password: $GUEST_PASS"
else
	PASS_INFO="password unchanged"
fi

step "directories"
install -d -o root -g wheel -m 755 /etc/gloma /etc/gloma/keys /var/gloma /etc/login.conf.d
install -d -o _gloma -g gloma -m 750 /var/gloma/run
install -d -o _gloma -g _gloma -m 700 /var/gloma/reports /var/gloma/history
[ -f /etc/gloma/registry ] || : > /etc/gloma/registry
chown root:_gloma /etc/gloma/registry
chmod 640 /etc/gloma/registry
printf '%s\n' "$CONTACT" > /etc/gloma/contact
chmod 644 /etc/gloma/contact

step "hub (glomad)"
rcctl enable glomad
rcctl restart glomad

step "sshd instance for gloma (127.0.0.1:2222)"
[ -f /etc/ssh/gloma_host_ed25519_key ] || \
    ssh-keygen -q -t ed25519 -N "" -f /etc/ssh/gloma_host_ed25519_key
install -o root -g wheel -m 644 sshd_config_gloma /etc/ssh/sshd_config_gloma
/usr/sbin/sshd -t -f /etc/ssh/sshd_config_gloma
[ -e /etc/rc.d/gloma_sshd ] || ln -s /etc/rc.d/sshd /etc/rc.d/gloma_sshd
rcctl enable gloma_sshd
rcctl set gloma_sshd flags -f /etc/ssh/sshd_config_gloma
rcctl restart gloma_sshd

step "main sshd: chat accounts are never allowed in"
if ! grep -q '^DenyGroups gloma' /etc/ssh/sshd_config; then
	cp -p /etc/ssh/sshd_config /etc/ssh/sshd_config.before-gloma
	{ echo "DenyGroups gloma"; cat /etc/ssh/sshd_config.before-gloma; } > /etc/ssh/sshd_config
fi
/usr/sbin/sshd -t
rcctl reload sshd

step "tor onion service"
if ! grep -q '^HiddenServiceDir /var/tor/gloma/' /etc/tor/torrc; then
	cat >> /etc/tor/torrc <<'TORRC'

# gloma chat
HiddenServiceDir /var/tor/gloma/
HiddenServicePort 22 127.0.0.1:2222
HiddenServiceMaxStreams 250
HiddenServiceMaxStreamsCloseCircuit 1
TORRC
fi
# proof-of-work defense against connection floods (Tor >= 0.4.8)
if ! grep -q '^HiddenServicePoWDefensesEnabled' /etc/tor/torrc; then
	cp -p /etc/tor/torrc /etc/tor/torrc.before-pow
	awk '{ print } $0 == "HiddenServicePort 22 127.0.0.1:2222" { print "HiddenServicePoWDefensesEnabled 1" }' \
	    /etc/tor/torrc.before-pow > /etc/tor/torrc
	if ! tor --verify-config -f /etc/tor/torrc >/dev/null 2>&1; then
		cp -p /etc/tor/torrc.before-pow /etc/tor/torrc
		echo "install: this tor has no PoW support, skipped"
	fi
fi
rcctl enable tor
rcctl restart tor
i=0
while [ ! -s /var/tor/gloma/hostname ] && [ $i -lt 60 ]; do sleep 1; i=$((i + 1)); done

echo
echo "gloma is installed."
if [ -s /var/tor/gloma/hostname ]; then
	echo "Onion address: $(cat /var/tor/gloma/hostname)"
else
	echo "Onion address not ready yet: cat /var/tor/gloma/hostname"
fi
echo "Guests:   torsocks ssh gloma@<onion>   ($PASS_INFO)"
echo "Admin:    doas glomactl add|del|list|reports"
echo
echo "Next: harden the admin access (see README: Hardening the server)."
