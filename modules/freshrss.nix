# FreshRSS — self-hosted RSS aggregator and reader.
#
# Uses the nixpkgs service module, which wires up php-fpm, a web server and a
# database for us. Running on nixos-dev (the laptop) by deliberate choice:
# it is reachable only while this machine is awake.
#
# NOTE for later: a feed reader is really home-server work — that host is
# headless, always on, and already opens port 80. If/when that hardware
# exists, this module can be imported there instead of here and the data
# migrated (just copy dataDir — sqlite keeps everything in there). Nothing
# here is host-specific except the baseUrl/virtualHost/listen trio.
#
# ACCESS: http://localhost:4080/ on this machine only. nginx is bound to
# loopback (see the listen block below) AND the firewall does not open 4080,
# so it is unreachable from the LAN two ways over. Exposing it would mean
# both widening that bind and opening the port — and note this serves plain
# HTTP, so the login would cross the LAN in cleartext.
#
# FIRST RUN: the service creates the default user with the password from
# passwordFile below. Change it in the UI afterwards, or rotate the 1Password
# item and re-run `refresh-secrets`.
{ ... }:
{
  services.freshrss = {
    enable = true;

    # Served on port 4080 rather than 80: this is a single-user reader, and
    # taking the default HTTP port on a dev laptop is more than it needs.
    #
    # baseUrl MUST include the port and match how the site is actually
    # reached, or FreshRSS builds wrong self-links and rejects some requests.
    baseUrl = "http://localhost:4080";
    virtualHost = "localhost";

    # nginx + php-fpm. The module configures both; nothing else on this host
    # uses nginx, so there is no vhost conflict to worry about.
    webserver = "nginx";

    # SQLite, deliberately. Note the nixpkgs module does NOT provision a
    # database server: setting type = "pgsql" only points FreshRSS at
    # localhost:5432 and leaves services.postgresql.enable = false, so
    # freshrss-config fails at first start unless you enable and seed
    # postgres yourself. For one user on a laptop that is all cost and no
    # benefit — sqlite needs no server and no credentials.
    database.type = "sqlite";

    defaultUser = "todd";

    # Seeds the FIRST login only; FreshRSS stores its own hash afterwards.
    #
    # OWNERSHIP MATTERS: freshrss-config runs as the `freshrss` user, NOT as
    # root, and it does a plain `cat` on this path. A root-owned 0400 file
    # therefore fails with "Permission denied" — and the service does not
    # abort, it carries on and creates the account with an EMPTY password.
    # Learned the hard way 2026-11-25. Correct mode is 0400 freshrss:freshrss.
    #
    # The file must also keep existing, because every rebuild re-runs
    # freshrss-config and it cats this path again. See the setup note at the
    # bottom for both.
    passwordFile = "/var/lib/freshrss/initial-password";

    dataDir = "/var/lib/freshrss";
  };

  # The freshrss module creates the vhost but sets no `listen`, so nginx
  # defaults it to 0.0.0.0:80 — both the wrong port for this and a wider bind
  # than wanted. Pin it to loopback on 4080.
  #
  # Both v4 and v6 loopback are listed because `localhost` resolves to ::1
  # first on this host; without the v6 entry a browser hitting
  # http://localhost:4080 gets connection-refused before it retries v4.
  services.nginx.virtualHosts.localhost.listen = [
    { addr = "127.0.0.1"; port = 4080; }
    { addr = "[::1]";     port = 4080; }
  ];

  # MANUAL SETUP, once, before the first rebuild that enables this:
  #
  #   1. Add a password to 1Password, e.g. op://Private/FreshRSS/password
  #   2. Write it where the service expects it, owned by the SERVICE user:
  #        sudo mkdir -p /var/lib/freshrss
  #        op read 'op://Private/FreshRSS/password' \
  #          | sudo tee /var/lib/freshrss/initial-password >/dev/null
  #        sudo chown freshrss:freshrss /var/lib/freshrss/initial-password
  #        sudo chmod 0400 /var/lib/freshrss/initial-password
  #
  # chown BEFORE the first rebuild. `chmod 0400` while still root-owned is
  # worse than leaving it 0644: the service cannot read it, does not fail,
  # and silently creates the account with no password at all.
  #
  # This is NOT in ~/.secrets.env.tpl because that file is injected into the
  # user's shell environment; a system service cannot read it.
  #
  # DO NOT DELETE the file afterwards, even though it only seeds the first
  # login. Every `nixos-rebuild switch` re-runs freshrss-config, which cats
  # this path unconditionally — so a missing file turns into a failed unit on
  # some unrelated future rebuild. Keep it, or change the password in the
  # FreshRSS UI (Settings -> Profile), which makes the file's contents
  # irrelevant while leaving it readable.
}
