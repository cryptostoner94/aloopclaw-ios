# AloopClaw iOS — build and verification report

## Result

The client is written, compiles cleanly, and its networking layer is verified against the
live backend. A signed-in device build is produced as an **unsigned IPA**. The simulator
slice and QA.tech E2E run are blocked by the environment described below.

| Item | Status |
| --- | --- |
| SwiftUI sources (5 tabs, auth, chat, teammates, runs, inbox, usage) | Done, 19 files |
| Compile (device, `arm64-apple-ios17.0`) | Passes, no errors |
| Live API contract (`/api/auth`, `/api/profile`, `/api/teammates`, `/api/runs`, `/api/approvals`, `/api/usage/summary`, `/api/templates`, `/api/chat`, `/api/tasks`) | 10/10 pass |
| Unsigned device IPA | `build/device/AloopClaw-unsigned.ipa` |
| Simulator `.app` zip | Blocked — no iPhoneSimulator SDK on this machine |
| QA.tech E2E | Blocked — no project credentials |

## Live verification

A harness compiled from the app's own `Models.swift` + `APIClient.swift` was run against
`https://aloopclaw-api.vercel.app` with a real account:

```
PASS signIn          qa-1796622976@aloopclaw.test @ qa-runner-s-workspace plan=starter
PASS profile         teammates=1 approvals=0 connections=5
PASS templates       8 templates, first=Research Brief Builder
PASS teammates       1 teammate, cap=$5.000
PASS runs            2 runs, first [COMPLETED]
PASS runDetail       events=7 tools=0 outputs=1 agent=Research Scout
PASS approvals       0 pending
PASS usage           plan=starter spent=$0.008 remaining=$1.992 lines=5
PASS chat            provider=openrouter model=openai/gpt-4o-mini
PASS createTaskAndPoll state=COMPLETED events=7 outputs=1 error=-
ALL CHECKS PASSED
```

`POST /api/tasks` with `requireApproval: false` reaches `COMPLETED` without any approval
step, so the Tessellate Studio self-approval path is intact.

## Environment blockers

- **No Xcode / iOS simulator SDK.** This Mac has Command Line Tools only; `xcrun --sdk
  iphonesimulator` fails. Device builds work by pointing `swiftc` at an iPhoneOS SDK.
- **No simulator runtimes.** `/Library/Developer/CoreSimulator/Profiles/Runtimes` is empty,
  so a simulator app could not be launched here even if it were built.
- **Revyl** rejects IPAs (`IPA files are not supported… upload a simulator-built .app`).
  A simulator zip must exist before the app can be run or tested through Revyl.
- **GitHub Actions** refuses to start jobs: account locked for a billing issue.
- **Bitrise** rejects the build trigger: no credits remaining.
- **Revyl Mac computers** are `NOT_AVAILABLE_ON_PLATFORM` on the current plan.
- **QA.tech** credentials (`proj_9OIZ`) were never provided, so its E2E tasks cannot be run.

## Producing the simulator build

On any Mac with Xcode installed:

```sh
xcodegen generate
xcodebuild -project AloopClaw.xcodeproj -scheme AloopClaw \
  -destination 'platform=iOS Simulator,name=iPhone 15' build test
```

or without a project:

```sh
./scripts/build-ios.sh          # uses xcrun to locate both SDKs
```

The script writes `build/device/AloopClaw-unsigned.ipa` and
`build/simulator/AloopClaw-simulator.zip`. Set `SIM_SDK` to an `iPhoneSimulator.sdk` path
if `xcrun` cannot find one.

## Installing the device IPA

The IPA is unsigned. Re-sign it with the user's own Apple ID (Sideloadly is already
installed) or an enterprise/development profile for `ai.aloopclaw.app`, then install.
The bundle contains:

- `CFBundleIdentifier` = `ai.aloopclaw.app`
- `MinimumOSVersion` = `17.0`
- `ALOOP_BACKEND_URL` = `https://aloopclaw-api.vercel.app`
