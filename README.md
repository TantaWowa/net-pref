# NetPref

NetPref is a Mac menu bar app that prefers Ethernet while it meets your minimum download speed. It can test Wi-Fi while Ethernet still carries your traffic, including when both adapters use the same router.

## Run it

Building requires macOS 13 or later and a Swift 5.9 or newer toolchain. From this directory, run:

```sh
make install
open ~/Applications/NetPref.app
```

Leave Wi-Fi joined to the network you want to use. Click **NetPref → Minimum Speed** and enter your floor in Mbps. The default is 10 Mbps and automatic switching starts when the app opens. macOS may ask for administrator authorization to change the service order. To run it after signing in, add NetPref to **System Settings → General → Login Items**.

Click **Check Both Now** to see independent download estimates and the source IP of each test. **Ethernet Adapter** lets you pick a specific adapter. Automatic uses the first configured Ethernet service with a network address in the current location. To test both interfaces from Terminal without changing any settings, run `make check`.

## When it switches

- Every two minutes, NetPref downloads a small sample over Ethernet. A download socket is bound to the selected interface for IPv4 and IPv6. DNS uses the Mac's resolver.
- If Ethernet falls below your minimum or a download fails, NetPref tests Wi-Fi next. The tests run one at a time so they do not compete with each other. When Wi-Fi is preferred, it checks both paths.
- Wi-Fi qualifies if it meets the floor or is at least 25% faster than the struggling Ethernet link. Ethernet qualifies again as soon as it meets the floor. When both are below the floor, Ethernet can also win by 25%. A working path wins over a failed one. Two failed paths leave the order alone.
- NetPref waits eight seconds, then confirms the decision with fresh downloads. It swaps the positions of the two services in the active macOS network location. All other services keep their positions. macOS handles a physically unplugged cable as soon as it detects the link loss.
- Pausing or quitting stops the checks and leaves the last service order in place. You can change it in **System Settings → Network → ••• → Set Service Order**.

Switching changes which path macOS prefers for new connections. An existing TCP connection can stay on its original path or need to reconnect. NetPref keeps both interfaces enabled. VPNs and apps that choose their own routes can override the system preference. If your broadband connection is the bottleneck, both interfaces may measure as slow.

## Measurement and data use

The default endpoint is Cloudflare's public download test. It sees the source IP and the download request from each tested path. NetPref discards the response body. The speed estimate times the body transfer and excludes the initial DNS, connection and TLS setup. A small sample estimates the speed to one server, and results can differ from a full line-speed test.

At the default floor, each probe downloads 250 KB. One Ethernet check every two minutes uses about 180 MB per 24 hours of continuous use, plus Wi-Fi and confirmation checks. Sample sizes scale with the floor, from 32 KiB to 4 MiB.

To use your own server, enter an HTTPS URL under **Minimum Speed**. Serve a file of at least 4 MiB and support byte ranges for efficient downloads, or use a URL that accepts `{bytes}` as the requested body size. Use a direct URL returning HTTP 200 or 206. Tests connect directly and bypass HTTP proxies. A server outage affecting both paths leaves the service order in place.

## Development

Run `make test` for the switching and service-order tests. `make app` produces a locally signed app bundle under `.build`. Set `BUILD_DIR` to choose a different build directory. NetPref uses AppKit, SystemConfiguration and the macOS copy of libcurl.

MIT licensed. See [LICENSE](LICENSE).
