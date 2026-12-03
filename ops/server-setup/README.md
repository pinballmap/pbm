# App droplet setup

Rebuilds the pbm app droplet from a fresh Ubuntu install. Use it for Ubuntu
upgrades (build a new droplet instead of running `do-release-upgrade`) and
for disaster recovery. The main Postgres database is a DO Managed Database.
The droplet only holds the Solid Cache database (Dokku postgres service
`pbm-cache`), which is fine to lose, so the droplet can be replaced at any
time. Solid Queue's jobs are in the managed database, so both droplets share
one queue during cutover and nothing is stranded.

- `pbm-server-inventory` is read-only. It prints the droplet's Dokku and host
  settings, with config var names but not their values.
- `settings.sh` holds the non-secret settings that `pbm-server-setup` applies.
- `pbm-server-setup` does the install. It's safe to rerun.
- `logrotate-dokku-pbm` rotates the app logs written by the Vector sink.
- `abuseipdb.sh`, `.service` and `.timer` load the ipset blocklist at boot
  and refresh it daily: the ipsum list plus `/home/dokku/tmp/banned_ips.txt`,
  which isn't in git. After editing that file, apply it with
  `systemctl start abuseipdb`.
- `blocked-agents.conf` is the nginx user-agent blocklist. It's kept out of
  git on purpose, so blocked clients can't see what to change to get around
  it. Copy it from the old droplet (step 1). `blocked-agents.conf.example`
  shows the format and blocks nothing; the script falls back to it, with a
  warning, if there's no copy.

Secrets aren't kept here. App config comes from the nightly `pbm-env-*.txt`
backup (see `ops/db-backup/README.md`), and the Let's Encrypt email is passed
in when you run the script.

## What a rebuild depends on

The goal is that a rebuild works from the repo and backups alone, even if
the old droplet is gone. The old droplet is only a fallback during cutover.

| Item | Source |
|---|---|
| Dokku, app settings, nginx, logs, blocklist, backup tooling | this repo (`ops/`) |
| `settings.sh` values | taken from the inventory once, then kept in git |
| `blocked-agents.conf` | copied from the old droplet; not in git. Fine to lose, but it starts empty |
| App env vars | nightly `pbm-env-*.txt` in S3 |
| `/etc/pbm-db-backup.env` | DO panel for the DB; a new IAM access key if the old one is lost |
| TLS certificate | issued fresh by Let's Encrypt |
| SSH keys | your machine / DO account |
| `banned_ips.txt` | copied if available; fine to lose |
| Database | DO Managed Database, not on the droplet |
| Cache database | created empty |
| Job queue | in the managed database |

If a rehearsal needs anything else from the old droplet, add it to the repo or
to a backup.

Third-party Dokku plugins have to be installed by the script; the built-in
ones come with Dokku. Compare the inventory's `plugin:list` against the
script. A plugin that holds data (e.g. a new service in `dokku postgres:list`
besides `pbm-cache`) means data on the droplet that may need
its own backup.

## One-time prep

- Give the current droplet a **Reserved IP** and point DNS at it. Cutover
  and rollback then mean moving the IP in the DO panel, which takes seconds
  and doesn't wait for DNS to update. DO hands out a new address; it can't
  reserve the droplet's current one. The droplet keeps its own IP too, so
  nothing goes down while DNS changes over:
  1. Lower the TTL on the DNS records a day ahead.
  2. Check nginx listens on all addresses: `ss -tlnp | grep nginx` should
     show `0.0.0.0` and `[::]` on 80 and 443, not a specific IP.
  3. Reserve the IP and assign it to the droplet.
  4. From your machine, check it answers, TLS and firewall included:
     `curl -sI --resolve pinballmap.com:443:RESERVED_IP https://pinballmap.com/`
  5. Point DNS at the Reserved IP. Update anything else that has the old IP
     written down, such as firewall allowlists or monitoring.

  Outbound traffic still leaves from the droplet's own IP, which changes with
  every rebuild. Anything that allowlists the server's IP (DB Trusted
  sources, API key IP restrictions) has to be updated per droplet.
- Set a root password on the droplet (`passwd`). The DO Recovery Console
  needs one, and it's the only way in if SSH breaks.

## Building a new droplet

### 1. Inventory the old droplet

From the project folder on your machine:

```bash
mkdir -p ~/pbm-ops
ssh root@OLD 'bash -s' < ops/server-setup/pbm-server-inventory > ~/pbm-ops/old-inventory.txt
scp root@OLD:/home/dokku/pbm/nginx.conf.d/blocked-agents.conf ops/server-setup/
```

The inventory goes outside the repo because it's only a reference and lists
IPs, domains and config var names. Fill in the blanks in `settings.sh` from
`~/pbm-ops/old-inventory.txt` and commit it. Look over
`blocked-agents.conf` but don't commit it; `.gitignore` keeps it out. Look
through the inventory for anything the
script doesn't handle, such as extra plugins, `docker-options`, `checks`,
`resource` limits, custom `ports`, files in `/etc/nginx/conf.d`, or other
`/etc/cron.d` jobs. Add those to the script or note them here.

Check that the Dokku release in `DOKKU_TAG` supports the new Ubuntu version.
Its bootstrap installs Docker from Docker's apt repo, which also has to
support that release.

### 2. Create and set up the droplet

Create a droplet on the new Ubuntu LTS with your SSH key, in the same region
as the managed DB. Add it to the database's **Trusted sources** in the DO
panel. Then:

```bash
scp -r ops root@NEW:/root/
ssh root@NEW 'mkdir -p /home/dokku/tmp'
scp root@OLD:/home/dokku/tmp/banned_ips.txt root@NEW:/home/dokku/tmp/
ssh root@NEW
LETSENCRYPT_EMAIL=you@example.com bash /root/ops/server-setup/pbm-server-setup
passwd   # for the Recovery Console
```

The script ends by listing anything left to do. On a new app it suspends the
`app.json` cron jobs so digest emails don't go out from both droplets.

### 3. Restore app config

Download the latest `pbm-env-*.txt` from the backup bucket with your own AWS
credentials. Copy the app's line (without the leading `#` comment) to the
droplet as `app-env.txt`, then:

```bash
eval "dokku config:set --no-restart pbm $(cat app-env.txt)"
shred -u app-env.txt
```

Then link the cache database. The alias gives the env var name
`config/database.yml` reads. The restore just set it to the old droplet's
URL, and `postgres:link` won't overwrite it, so unset it first.
`DOKKU_POSTGRES_AQUA_URL` is left over from an unused queue database, so it
goes too if it's there:

```bash
dokku config:unset --no-restart pbm DOKKU_POSTGRES_BLACK_URL DOKKU_POSTGRES_AQUA_URL
dokku postgres:link pbm-cache pbm --alias DOKKU_POSTGRES_BLACK
dokku config:show pbm | grep DOKKU_POSTGRES   # one URL, naming pbm-cache
```

Delete your local copy too. Then fill in `/etc/pbm-db-backup.env` (the values
are in the same DO panel page as before) and test it with
`/usr/local/bin/pbm-db-backup`.

### 4. Deploy

Deploy the same commit production is running. The `release` phase runs
`db:migrate` against the production database.

```bash
git remote add new dokku@NEW:pbm
git push new master
```

If the script warned that this Dokku can't suspend cron for an app, run
`crontab -r -u dokku` on the droplet after every deploy until cutover.

### 5. Test before cutover

Compare the two droplets:

```bash
ssh root@NEW 'bash -s' < ops/server-setup/pbm-server-inventory > ~/pbm-ops/new-inventory.txt
diff ~/pbm-ops/old-inventory.txt ~/pbm-ops/new-inventory.txt
```

Then give the new droplet a temporary self-signed certificate. The app
redirects to HTTPS, and nothing answers there until cutover:

```bash
dokku certs:generate pbm pinballmap.com
```

Then open a throwaway Chrome profile that sends pinballmap.com to the new
droplet, while your other windows stay on production (`chromium` works too):

```bash
google-chrome --user-data-dir=/tmp/pbm-test --host-resolver-rules="MAP pinballmap.com NEW_IP, MAP www.pinballmap.com NEW_IP"
```

Expect a certificate warning, since Let's Encrypt isn't set up yet; click
Advanced, then Proceed. The warning is also how you know you're on the new
droplet. Images load from www.pinballmap.com, so open
`https://www.pinballmap.com` once and Proceed there too, or they show broken. Use a fresh profile rather than `/etc/hosts`: a browser that has
visited pinballmap.com remembers to require HTTPS (HSTS) and won't let you
past the warning.

Check the map, search, login, an API call, and an image upload. These all
hit the production database and S3, so clean up anything you create. Close
the window and `rm -rf /tmp/pbm-test` when you're done.

For a quick check without a browser:

```bash
curl -k --resolve pinballmap.com:443:NEW_IP https://pinballmap.com/api/v1/regions.json | head -c 300
```

Reboot the new droplet once and confirm it comes back with SSH and the app up.

Run `ssh root@NEW 'ssh -V'`. If it's OpenSSH 10.6 or later and your keys
still start `ssh-ed25519`, do [Switching to post-quantum SSH
keys](#switching-to-post-quantum-ssh-keys) after cutover.

### 6. Cutover

1. Move the Reserved IP to the new droplet.
2. From your machine, confirm traffic reaches the new droplet. The issuer is
   your self-signed `pinballmap.com` cert there, and Let's Encrypt (`R11` or
   similar) while it's still the old one:

   ```bash
   curl -vsI https://pinballmap.com 2>&1 | grep -i issuer
   ```

   Then right away, `dokku letsencrypt:enable pbm`. Until it finishes,
   browsers get a certificate error they can't click past (the site requires
   HTTPS). It usually takes under a minute; if it fails, wait a minute and
   rerun it.
3. `dokku cron:set pbm maintenance false` on the new droplet. On the old
   one, run `dokku cron:set pbm maintenance true` (or, if that errors on its
   older Dokku, `crontab -r -u dokku`) and
   `rm /etc/cron.d/pbm-db-backup`.
4. Point your `dokku` git remote at the new droplet.

### Rollback

Move the Reserved IP back, and swap the cron steps above. Keep the old
droplet powered off for a couple of weeks before destroying it.

## Routine updates

Unattended upgrades install Ubuntu security updates on their own, but not
nginx. nginx comes from nginx.org's apt repo, because Ubuntu's package lags
behind on security releases, and only `dokku-update` (below) upgrades it.
When nginx.org announces a security release, run it then rather than waiting
for the next routine update. To update everything else, run:

```bash
dokku-update run -s
```

In order, it:

1. Upgrades all Ubuntu packages (`-s`), including `dokku`, `herokuish`,
   `plugn` and `sshcommand`. Dokku's built-in plugins come with `dokku`.
2. Runs `dokku plugin:update`, which updates the postgres and letsencrypt
   plugins. Plain `apt upgrade` doesn't update these.
3. Rebuilds the app (`dokku ps:rebuild --all`) and waits two minutes.
4. Removes old containers and images (`dokku cleanup --global`).

If Docker is upgraded, the app is down for a few seconds while Docker
restarts. The rebuild in step 3 brings it back.

When it finishes, always `reboot`, even if the login message doesn't say
`System restart required`. A Docker restart can leave the Vector container
running but unable to read app logs, so `pbm.log` stays empty (this happened
in Nov 2026). A reboot also loads any new kernel. After about a minute, SSH
back in and check:

```bash
uname -r                                     # the new kernel, if one was installed
dokku ps:report pbm | grep -i running
ipset list blackhole -t | grep entries       # if 0: systemctl start abuseipdb
tail -n 3 /var/log/dokku/apps/pbm/pbm.log    # should show requests from the last minute
```

If apt asks whether to replace an nginx config file, keep the current
`/etc/nginx/nginx.conf` (N): Dokku relies on it. Taking the new
`/etc/logrotate.d/nginx` (Y) is fine. nginx stops while apt waits for the
answer, so the site is down until the upgrade finishes. Before rebooting,
check `nginx -t`.

If `pbm.log` isn't getting new lines, run
`dokku logs:vector-stop && dokku logs:vector-start`.

Then load the site.

Updating the postgres plugin doesn't change the Postgres version that
`pbm-cache` runs. That's a separate `dokku postgres:upgrade`, and since the
cache is fine to lose, there's no need to keep it current.

## Giving someone deploy access

Adding their key in the DO panel isn't enough. DO only copies account keys
onto a droplet when it's created. Ask them for their **public** key (e.g.
`id_ed25519.pub`, one line starting `ssh-ed25519`).

To let them deploy (`git push`), add the key to Dokku. The name is just a
label for `ssh-keys:list` and `ssh-keys:remove`; it doesn't have to match the
comment at the end of the key:

```bash
echo 'ssh-ed25519 AAAA...their key... comment' | dokku ssh-keys:add theirname
dokku ssh-keys:list
```

They can check it with `ssh dokku@SERVER_IP apps:list`, which should show
`pbm`.

Only if they also need a root shell, append the key to root's keys. Use `>>`,
not `>`, which would replace the file and lock you out. Keep the whole key on
one line:

```bash
echo 'ssh-ed25519 AAAA...their key... comment' >> /root/.ssh/authorized_keys
```

Stay logged in until they've confirmed `ssh root@SERVER_IP` works.

On a rebuild, `pbm-server-setup` adds every key in root's
`authorized_keys` to Dokku. A key that's only in Dokku has to be added again
by hand.

## Switching to post-quantum SSH keys

Ed25519 keys may become breakable by quantum computers (NSA advisory, Dec
2026). An attacker who can break your key could log in as you, but SSH
sessions are already encrypted with post-quantum key exchange
(`mlkem768x25519-sha256`), so recorded traffic is safe either way. This
replaces your login key with `ssh-mldsa44-ed25519`, which needs OpenSSH 10.6
or later on both your machine and the droplet. Until then, skip it.

1. Check both sides. The first two should print 10.6 or later, and the last
   two should each print an `mldsa` line:

   ```bash
   ssh -V
   ssh root@SERVER_IP 'ssh -V'
   ssh -Q key | grep -i mldsa
   ssh root@SERVER_IP 'ssh -Q key' | grep -i mldsa
   ```

2. On your machine, make the new key. Give it a passphrase. Note the file
   name it prints, e.g. `~/.ssh/id_mldsa44_ed25519`. If `-t` is refused,
   `man ssh-keygen` lists the right name under `-t`.

   ```bash
   ssh-keygen -t mldsa44-ed25519
   ```

3. Log in the usual way and **stay logged in until step 5 is done**. Add
   the new public key for root and for Dokku. Copy the `.pub` file's one line;
   use `>>`, not `>`:

   ```bash
   echo 'ssh-mldsa44-ed25519 AAAA...new key... comment' >> /root/.ssh/authorized_keys
   echo 'ssh-mldsa44-ed25519 AAAA...new key... comment' | dokku ssh-keys:add admin-pq
   ```

4. In a **second terminal**, check that the new key alone works for both:

   ```bash
   ssh -o IdentitiesOnly=yes -i ~/.ssh/id_mldsa44_ed25519 root@SERVER_IP exit && echo root OK
   ssh -o IdentitiesOnly=yes -i ~/.ssh/id_mldsa44_ed25519 dokku@SERVER_IP apps:list
   ```

   Don't continue unless you see `root OK` and `pbm`.

5. Remove the old key. Get its fingerprint on your machine with
   `ssh-keygen -lf ~/.ssh/id_ed25519.pub`. On the droplet, find that
   fingerprint in `dokku ssh-keys:list` (the setup script names keys
   `admin1`, `admin2`, ...) and remove that name:

   ```bash
   dokku ssh-keys:remove admin1
   ```

   Then open `/root/.ssh/authorized_keys` with `nano` and delete the line
   starting `ssh-ed25519` that ends with your old key's comment. Repeat
   step 4 in the second terminal before logging out of the first.

6. Add the new public key to the DO panel (Settings → Security) so new
   droplets get it, and delete the old one. If DO won't accept the new key
   type, keep the old key there for creating droplets and repeat this
   section after each rebuild.

7. Update anything else that uses the old key: other computers you deploy
   from, and anyone you gave deploy access (they make their own new key).
   Keep `~/.ssh/id_ed25519` until nothing uses it, then delete it.

The droplet also proves its identity with a host key. Check which type
you're getting with `ssh -v root@SERVER_IP exit 2>&1 | grep 'Server host key'`.
Ubuntu creates host keys when it installs sshd, so a droplet built on a
release with OpenSSH 10.6 or later should already show an `mldsa` type. If it
still shows `ssh-ed25519`, leave it until the next rebuild.

## Keeping this current

Anything changed on the droplet by hand is lost the next time it's rebuilt,
unless it's also added here. After changing server settings, update
`settings.sh` or the script, and rerun the inventory to check the result.
