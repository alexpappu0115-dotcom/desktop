# public-site - the public download site

A static site (plain HTML and CSS, no JavaScript, no tracking) that lists the **generic** desktop builds for download, with versions, SHA256 checksums and the generic user guides. It is built and deployed by `.github/workflows/public-downloads.yml`.

## What is here

| Path | What it is |
|---|---|
| `index.html` | The download page. Cards, version and checksums are filled in at build time. |
| `guides/` | The generic guides: install (Windows, Mac, Linux), server details, connecting, unattended access, multiple monitors, troubleshooting. |
| `style.css`, `_headers` | Styling and Cloudflare Pages security and cache headers. |
| `build-site.py` | Assembles the finished site: copies this folder, adds `downloads/` with the five files, `SHA256SUMS` and `version.json`, and fills in the page. Not published. |
| `README.md` | This file. Not published. |

## Generic vs preconfigured

| | Generic (this site) | Preconfigured (never on this site) |
|---|---|---|
| Server | None built in. The user enters their own ID/relay server and key. | Our server, address and key built in and locked. |
| Unattended access | Not set up. The user can set their own permanent password. | Set up by the installer with a random per-device password. |
| Password record / drop box | None. | A record is kept for the administrator and delivered to a drop box. |
| Install scripts | None (Linux package has no setup script or timers; Mac is a plain disk image). | Install scripts and a package with setup scripts. |
| Personal names, keys, hosts | None. Enforced by a scan. | Present. |
| Where it is published | This public site. | The access-protected console, our own copies. |

The generic build is the same source as the preconfigured one, switched by the `variant` input of `flutter-build.yml` (`generic` or `preconfigured`, default `preconfigured`). `generic` sets `DESKTOP_GENERIC=1`, which makes `libs/hbb_common/build.rs` compile the app with no server preset, and `build.py` build a Linux package without the setup script.

## How a release works

1. A `v*` tag push (or a manual run) starts `public-downloads.yml`.
2. The scanner self-test proves the scan rejects bad input.
3. The generic build runs for Mac (Apple silicon and Intel), Windows (installer and MSI) and Linux (.deb). Each platform scans its own output for the server address, the personal domain, the drop box, the server key, and setup or password-script code, and fails the build if it finds any.
4. `assemble` downloads only artifacts named `desktop-generic-*`, builds the site, and asserts the site holds nothing but the generic files and guides (no packages with scripts, no `docs/guides/preconfigured`, no keys or hosts). The result is uploaded as the `public-site-dist` artifact, which is the preview.
5. `deploy` publishes `public-site-dist` to Cloudflare Pages, but only when the run is a tag push or a manual run with the **deploy** box ticked, **and** both repo secrets exist. Otherwise it skips with a notice.

## Going live checklist

1. A Cloudflare Pages project named `desktop-downloads` (production branch `main`).
2. A custom domain on that project (a subdomain of the site's domain).
3. Two repository secrets: `CLOUDFLARE_API_TOKEN` (token scope: **Account > Cloudflare Pages > Edit**) and `CLOUDFLARE_ACCOUNT_ID`.
4. Run **public downloads** manually with **deploy** ticked, or push a `v*` tag.

The deploy command is `wrangler pages deploy public-site-dist --project-name=desktop-downloads --branch=main`.

## The preconfigured guides

`docs/guides/preconfigured/` holds the guides for the preconfigured package. They are not part of this site. The workflow asserts they are not in the output. They will be served behind the access-protected console.
