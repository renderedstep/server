# The private install

One machine runs the app for its owner's devices on a tailnet, nobody else. It
listens on `127.0.0.1` only; `tailscale serve` gives it an https address on the
tailnet and is the one way in. This leaves any public deployment (Kamal,
`config/deploy.yml`) unchanged.

| Piece | Where |
| --- | --- |
| Checkout | `~/.local/share/text-adventure-web/app` |
| Settings | `~/.local/share/text-adventure-web/deploy.env` (from `deploy/local/deploy.env.example`) |
| Secrets | `~/.local/share/text-adventure-web/secrets.env`, mode 600 |
| Web | `bin/start` on `127.0.0.1:3200`, `deploy/local/text-adventure-web.service` |
| Line reader | `bin/pointer-classifier` on `127.0.0.1:3201`, `deploy/local/text-adventure-web-reader.service` |
| Address | `https://<machine>.<tailnet>.ts.net:8445` |

## Install

```sh
root=~/.local/share/text-adventure-web
git clone <repo> "$root/app"
cp "$root/app/deploy/local/deploy.env.example" "$root/deploy.env"   # edit paths and RAILS_ALLOWED_HOSTS
install -m 600 /dev/null "$root/secrets.env"                        # SECRET_KEY_BASE, model key
(cd "$root/app" && bundle install && bin/rails engine:build && bin/rails assets:precompile)

cp "$root/app/deploy/local/"*.service ~/.config/systemd/user/
systemctl --user daemon-reload
systemctl --user enable --now text-adventure-web-reader text-adventure-web
loginctl enable-linger "$USER"

tailscale serve --bg --https=8445 http://127.0.0.1:3200
```

`RAILS_ALLOWED_HOSTS` must name the tailnet host, or Rails refuses every request
that arrives through it. `/up` is exempt, so
`curl http://127.0.0.1:3200/up` checks the app from the machine itself.

## Update

```sh
(cd ~/.local/share/text-adventure-web/app && git pull && bin/update)
systemctl --user restart text-adventure-web
```

## Scenes as Ren'Py visual novels

A story's opening, or one game's turns, can be built as a Ren'Py web build and
played at `https://<machine>.<tailnet>.ts.net:8445/renpy/`, from the same
process at the same address (`app/models/renpy.rb`). Building needs the Ren'Py
SDK; the app serves and runs without it.

Fetch the SDK and its web support once, outside the checkout, check them against
<https://www.renpy.org/dl/8.6.2/checksums.txt>, and unzip the web support into
the SDK folder so `web/` sits beside `renpy.sh` (Ren'Py's launcher cannot
install it without a window):

```sh
root=~/.local/share/text-adventure-web
mkdir -p "$root/renpy-dl" && cd "$root/renpy-dl"
curl -fLO https://www.renpy.org/dl/8.6.2/renpy-8.6.2-sdk.tar.bz2
curl -fLO https://www.renpy.org/dl/8.6.2/renpy-8.6.2-web.zip
curl -fLO https://www.renpy.org/dl/8.6.2/checksums.txt
sha256sum renpy-8.6.2-sdk.tar.bz2 renpy-8.6.2-web.zip   # compare with checksums.txt
tar -xjf renpy-8.6.2-sdk.tar.bz2 -C "$root"
(cd "$root/renpy-8.6.2-sdk" && unzip -q "$root/renpy-dl/renpy-8.6.2-web.zip")
```

Then add two settings to `deploy.env`:

```sh
TA_RENPY_SDK=/home/you/.local/share/text-adventure-web/renpy-8.6.2-sdk
TA_RENPY_ROOT=/home/you/.local/share/text-adventure-web/renpy-builds
```

`TA_RENPY_ROOT` is where builds are written and what `/renpy` serves; it is
outside the checkout so a re-clone keeps them. Restart the unit once so the web
process reads it, then build from the checkout with the same settings:

```sh
cd ~/.local/share/text-adventure-web/app
set -a && . ../deploy.env && set +a
bin/rails 'renpy:build[The Lunar Cartographer]'      # the opening
PLAYTHROUGH=<id or token> bin/rails renpy:build       # one game's turns
```

Each build is a new folder named by the story or game and a digest of its
script, listed newest first at `/renpy/` beside the Ren'Py licence link. A build
needs no restart. Building is only ever this command: no page view starts one.

### Pictures from fal

The placeholders are replaced by pictures bought from fal, kept in
`TA_ART_ROOT` (set it in `deploy.env` to a folder beside the databases). The
web process never needs the fal key: `rake art:generate` reads it from
1Password at run time with the service account token in
`~/.config/op/service-account-token`, and nothing else reads it. Print the
prompts and the bill first, which is free, then make the pictures under a cap
and build again:

```sh
bin/rails 'art:prompts[The Lunar Cartographer]'                     # keys, prompts, bill
CAP=0.06 ONLY=<key> bin/rails 'art:generate[The Lunar Cartographer]'
bin/rails 'renpy:build[The Lunar Cartographer]'
```

## Roll back

To go back to a previous version, check out the earlier commit in the checkout
and restart the unit. To take the app off the tailnet entirely:

```sh
tailscale serve --https=8445 off
systemctl --user disable --now text-adventure-web text-adventure-web-reader
```

Unsetting `RAILS_ALLOWED_HOSTS` turns host checking off again, should the
address change before the setting does.
