# [Scarlett to Headset Relay](https://ethansk.github.io/scarlett-headset-relay/)

Hear the same mix on a wireless headset while your Mac keeps sending audio to the Scarlett. This menu bar app copies **Loopback 1–2** to an EPOS headset so you can boost quiet audio with Gain. Your recording apps keep their audio devices and your microphone stays selected. The relay has no music player controls, saves no audio and adds no virtual device.

[Try the silent demo](https://ethansk.github.io/scarlett-headset-relay/#demo) · [Ethan’s setup](https://ethansk.github.io/ethan-setup/#scarlett) · [Report an issue](https://github.com/EthanSK/scarlett-headset-relay/issues)

## Copy Ethan’s Setup

- **Computer** plays through the Focusrite Scarlett 18i8 (3rd Gen) and Yamaha HS8 speakers. The Mac stays on Scarlett 18i8 USB.
- **Headset** copies the mix to an EPOS IMPACT 500 through a BTD 900c USB dongle. With speaker muting enabled, the desk goes quiet and the Scarlett keeps feeding Loopback. Stop restores a mute the relay applied. A speaker pair already muted before Start stays muted.
- **Speech** uses a separate [ModMic Wireless on the headset boom](https://ethansk.github.io/ethan-setup/#microphone). You can keep your own microphone. Direct Bluetooth to the IMPACT 500 is an alternative to USB. Each connection remembers its own gain.

Ethan uses [H Chat](https://ethansk.github.io/hello-chat/) for the Headset and Computer commands. His optional output router is private. You can do the same listening switch from the relay menu with the Scarlett selected, without H Chat or a separate router.

## Gain and USB volume

**Gain** changes the copy sent to the headset. Double-click to return to the starting gain. A limiter reduces loud peaks before playback.

**USB volume** adjusts the BTD 900c receiver itself, even when the relay is stopped. It follows the level reported by macOS. Changing gain leaves this level alone. The slider is disabled during a switch, on Bluetooth, or if the receiver is muted or unavailable. Connecting a device never applies a saved volume.

## Build on Your Mac

Source only. Use an Apple silicon Mac running macOS 14 or later with Xcode command line tools, Python 3 and the hardware above. The app checks the exact models, output identities and channel layout. Other interfaces and headsets are unsupported.

1. Plug in the dongle and pair your headset with it, or connect the headset directly over Bluetooth. For both options, make both outputs visible during the first build. Use 48 kHz for USB. Direct Bluetooth supports stereo at 44.1 or 48 kHz. Use a separate microphone so the headset remains in stereo.
2. In Focusrite Control, send the playback mix you want to hear to **Loopback 1–2**. Keep your speaker outputs separate. Select **Scarlett 18i8 USB** in macOS Sound. The relay expects the 20-input layout with Loop 1 and Loop 2 at inputs 11 and 12.
3. Build and open the app from the folder where you want to keep it.

```sh
git clone https://github.com/EthanSK/scarlett-headset-relay.git
cd scarlett-headset-relay
./Source/build.sh
open "outputs/Scarlett to Headset Relay.app"
```

4. Allow Microphone access for reading Scarlett inputs. Choose **Connection** in the menu bar, start at low volume and click **Start**. Check the Loopback and EPOS send meters, then listen. **Stop** ends the copy. Login launches the app stopped.
5. Optional speaker mute requires Focusrite Control and Accessibility permission for the relay. The relay looks for **Monitor Outputs 1–2** across Focusrite windows, including other displays and Spaces. It restores the routing page and scroll position after inspection. If Focusrite Control shows only a Scarlett Solo, the 18i8 mixer is unavailable. Check the device name in Settings before retrying. The relay never mutes another output or silently skips the requested mute. Leave Loopback running.

The first build reads connected EPOS outputs and writes an ignored `DeviceIDs.local.json`. To add a missing connection or change hardware, stop and quit, move that file aside, connect the intended outputs and rebuild. Keep that file, the built app, command output and local logs private. The build uses a local signing identity when available and ad hoc signing otherwise. There is no prebuilt or notarized download.

### Two connections to one headset

If both links are configured, a successful USB start or switch can disconnect the idle direct link once using [blueutil](https://github.com/toy/blueutil) at `/opt/homebrew/bin/blueutil`. This keeps the pairing. It skips selected, active or ambiguous endpoints. It does not monitor later reconnections. Without blueutil, disconnect the unused direct link in Bluetooth settings. Reconnect it before switching back to Bluetooth in the menu.

### Commands and checks

```sh
./outputs/relayctl verify --destination usb
./outputs/relayctl status
./outputs/relayctl start --destination usb
./outputs/relayctl stop
```

Use `bluetooth` for direct output. Start sends audio and uses the saved mute choice. The optional `--prepare-source` adapter requires Ethan’s separate output router. Ordinary Start never requests it.

The build runs synthetic tests for stereo audio, short gaps, silence, the limiter, route changes, mute recovery, settings, the command socket and updates. For a physical check, play something, switch to Headset, pause, resume and return to Computer. Confirm that the microphone and recording inputs stayed put. “Waiting for Loopback audio” means input delivery stalled for over two seconds. Silent samples are valid audio. Check `inputActive`, `longestInputGapMs` and `lastUSBStartBluetooth` if the sound cuts out.

### Website and license

Run `./scripts/artwork.sh` on macOS to regenerate the icon and social image, then `python3 -m http.server --directory docs` to preview the site. The demo only changes the diagram.

Source-available under the [Ethan Source-Available No-Sale Terms v1.1](LICENSE). See [coverage and exclusions](LICENSING.md). Independent of Focusrite and EPOS.
