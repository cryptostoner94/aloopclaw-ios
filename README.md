# AloopClaw iOS

The AloopClaw iOS client: five tabs (Home, Chat, Teammates, Inbox, Usage) speaking to
`https://aloopclaw-api.vercel.app` through the cookie-based session API.

## Layout

- `Sources/App` — app entry point, root routing, tab bar.
- `Sources/Core` — models, API client, session/offline state, theme, components.
- `Sources/Features` — Auth, Home (runs + new task + run detail), Chat, Teammates, Inbox, Usage.
- `Sources/Support/Info.plist` — includes `ALOOP_BACKEND_URL`.
- `UITests` — end-to-end sign-up, five-tab, chat, teammate and run coverage.
- `project.yml` — XcodeGen spec for Xcode builds (target `AloopClaw`, iOS 17.0).

## Build without Xcode

`scripts/build-ios.sh` compiles the sources directly with `swiftc` against the iOS SDKs,
producing an unsigned device IPA and (when a simulator SDK is available) a simulator zip.
Set `DEVICE_SDK` / `SIM_SDK` to the SDK paths, or use `xcrun --sdk ...` defaults.

```sh
DEVICE_SDK=/path/iPhoneOS.sdk SIM_SDK=/path/iPhoneSimulator.sdk ./scripts/build-ios.sh
```

## Build with Xcode

```sh
brew install xcodegen
xcodegen generate
xcodebuild -project AloopClaw.xcodeproj -scheme AloopClaw -destination 'generic/platform=iOS' build
```

## Notes

- Sessions persist through `HTTPCookieStorage`; the backend issues a 14-day `ac_session` cookie.
- Every screen has loading, empty, offline and retry states; no placeholder data is bundled.
- Task creation sends the real recipient address in the instructions, never the run title.
