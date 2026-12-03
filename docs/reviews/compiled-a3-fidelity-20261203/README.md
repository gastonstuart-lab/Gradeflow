# Compiled Flutter `3.38.9` Review Screenshots — A3 Design Fidelity (`eed7547`)

Captured directly in real headless Chrome from the compiled Flutter Web bundle (`flutter build web --no-wasm-dry-run --pwa-strategy=none -t lib/communication_demo_main.dart -o build/web-comm-demo`) with **0 console/runtime errors** and **0 mockups / synthetic images**.

- **Compiled Implementation Commit:** `feat/comm-a3-design-fidelity` @ `eed7547b953d978fdd7f50f9e5ac5d2f0d60d29c`
- **Approved A3 Design Reference:** `preview/communication-review-antigravity-20261202` @ `1798b712af6dc6ab508bbabd3553e0e8c6fb5d8e`
- **Shared Production Architecture:** Both `CommunicationHubScreen` (`lib/screens/communication_hub_screen.dart`) and the interactive review app (`lib/communication_demo_main.dart`) render the exact same `CommunicationCentreView` on InstructOS `lightTheme` / `darkTheme` and `InstructOSDesign` tokens.
- **Scoped Integration & Security Approval Packet:** [docs/releases/communication-rc-integration-approval-packet.md](../../releases/communication-rc-integration-approval-packet.md)

---

## 1. Teacher Inbox & Unified Messages — Light Mode (Desktop `1440×900`)
![Teacher Inbox Messages Light 1440x900](01-desktop-1440x900-messages-light.png)

## 2. Canonical PDF Modal — Live Native Chrome PDF Renderer (`<iframe type="application/pdf">`, Desktop `1440×900`)
![Live Chrome PDF Renderer Modal 1440x900](02-desktop-1440x900-pdf-modal-light.png)

## 3. School Notices — Search, Filters, Inline PDF Card & Provenance Log (Desktop `1440×900`)
![School Notices Light 1440x900](03-desktop-1440x900-notices-light.png)

## 4. Shared Canonical Documents — Search & Scope Filters (Desktop `1440×900`)
![Shared Canonical Documents Light 1440x900](04-desktop-1440x900-documents-light.png)

## 5. Attendance Office View — Grace Office Persona, KPI Strip, Metadata Card & Neutral Handled Status (Desktop `1440×900`)
![Attendance Office View Light 1440x900](05-desktop-1440x900-office-light.png)

## 6. Teacher Inbox & Unified Messages — Dark Mode (Desktop `1440×900`)
![Teacher Inbox Messages Dark 1440x900](06-desktop-1440x900-messages-dark.png)

## 7. Teacher Inbox — Surface Pro Viewport (`1280×800`, Light Mode)
![Teacher Inbox Surface 1280x800](07-surface-1280x800-messages-light.png)

## 8. Teacher Inbox — Phone Viewport (`390×844`, Light Mode)
![Teacher Inbox Mobile 390x844](08-mobile-390x844-messages-light.png)

---

## Direct Comparison vs. Approved A3 Prototype (`1798b71`) — Remaining Discrepancies

| # | Area | Approved A3 Prototype (`1798b71`) | Compiled `eed7547` | Severity & Disposition |
| --- | --- | --- | --- | --- |
| 1 | **Traditional Chinese (`繁中`) UI toggle** | Top shell bar includes `繁中` / `EN` toggle localizing chrome, dock, tabs, and controls. | English-only chrome (consistent with current InstructOS Flutter app baseline). | **Minor / Known scope deferral** — keep out of RC feature freeze unless owner explicitly prioritizes i18n. |
| 2 | **Department Notice audience label** | Displays human-readable `Science Department` on the notice list card. | Notice card #2 shows raw ID `science-dept` (`Ms. Mei Lin · science-dept`) because `SchoolNotice.audienceLabelFor('science-dept')` currently falls back to the raw string. | **Tiny polish fix (1 line)** — map `'science-dept'` → `'Science Department'` (and generic title-case fallback) in the RC integration pass. |
| 3 | **Confidential thread title wrapping** | Wraps `"Principal Grace Wu\n(Confidential)"` cleanly across 2 lines in the sidebar card. | Clips with ellipsis (`"Principal Grace Wu (Confidenti..."`) due to `maxLines: 1`. | **Tiny polish fix (1 line)** — allow `maxLines: 2` on thread titles in `UnifiedMessagesWorkspace`. |
| 4 | **Demo dock highlight in Office View** | Bottom dock switches active pill from `Communication` to `Office` when entering Office View. | In `05-desktop-1440x900-office-light.png`, `Communication` stays highlighted on the demo dock when navigating via the header's `Office View` pill (sync works when clicking `Office` on the dock directly). | **Tiny demo polish (3 lines)** — add optional `onTabChanged` callback to `CommunicationCentreView` in the RC pass. |
| 5 | **PDF viewer chrome** | Static HTML white card preview (`PDF Preview · Page 1 of 1`). | Renders **real `%PDF-1.4` bytes in Chrome's live native PDF viewer** (dark toolbar, page thumbnails, zoom, print, download) **plus** a `Structured view` toggle matching the light card layout. | **Intentional functional upgrade** — real PDF rendering beats static HTML simulation; `Structured view` toggle preserves the clean reading mode. |
| 6 | **Class 7B shortcut, Class Attendance trigger & Admin Composer workspace** | Prototype simulated Home/Planner/Classes cards, Class 7B's `Staff notes & shared documents` shortcut, `Students & Attendance` → `Send follow-up to Office`, and a separate `Admin` workspace tab. | `Home`, `Planner`, `Classes`, and `AdminWorkspaceScreen` already exist as real production Flutter screens on `commercial-basic/teacher-journey-parity` and are intentionally **not** modified yet under Red-risk rules. | **Covered in Scoped Integration Approval Packet** (next step after sign-off). |
| 7 | **Notice contextual shortcut & Toast confirmation banner** | `Open Planner (preview link)` button on timetable notice and dark floating toast on send/handle. | Not yet wired in `eed7547`. | **Optional polish** — non-blocking for 2-computer RC testing. |
