# Mockups

The record of how each view should look, as plain HTML: open `index.html` in a
browser and zoom with Ctrl and scroll. No build step and no script. An agent
reads a mockup's source like any file, so it costs nothing until opened.

A shot of the view as built goes in only when it shows something the mockup
can't, and then as one final PNG, so the repo does not fill with images.

To see a board as an image:

    chromium --headless --window-size=1360,1040 \
      --screenshot=/tmp/board.png "file://$PWD/docs/design/<board>.html"

## From the canvas

The 20 boards of the "Envio" design canvas were exported here on 2026-11-07,
one file per board, `carbon-*.html` and `airmail-*.html`. They keep the
canvas's layout, so they have inline styles and their own size (1360 × 1040,
the icon boards 1360 × 900). `docs/10-design.md` names them by file.

Fonts load from Google Fonts (Inter, IBM Plex Mono, Lora), so offline they fall
back to system fonts unless installed.

The canvas notes that changed the first boards are kept in
`docs/10-design.md` under "Changes to the first boards"; where a board and that
section disagree, the section wins.

Added after the export: the meeting invite card (0.2.0), at the foot of
`carbon-reading` and `airmail-reading`, in light and dark. It shows every state:
open, with a note, answered, updated, cancelled, reply, sending and send failed.

Also added: "Attachments above the body", in `carbon-reading` and
`airmail-reading` (phone, a long reply chain) and as frame 11 of
`carbon-two-pane` (wide). The attachment rows moved from under the body to
between the header (and the invite card) and the body; frame 2 of both
reading boards shows the new order.

Also added (0.2.0, notifications): Settings → Notifications, at the foot of
`carbon-prompts` and `airmail-prompts` (light) and `carbon-dark` and
`airmail-dark` (dark). Each shows the Settings list with the new entry after
Sync, the page (a switch per account, "Show sender and subject", and the
"Keep checking in the background" help with the Terminal command) and the
all-accounts-off state. The command text is a TODO until confirmed on the phone.

Also (#356): the archive, trash, send, pencil, check and external-link glyphs in
`carbon-` and `airmail-` inbox, compose and reading are Lucide 0.460.0 now, as in
the app; `*-menu-icons` has the mapping for every sheet and menu item.

Also (#381): `carbon-ms-refused` and `airmail-ms-refused`, the email step when the address is a Microsoft one (light and dark): the info notice "Microsoft accounts aren't supported yet" and one "Change address" button. A second frame, labelled "Follow-up: #384 (MX lookup)", shows the custom-domain wording. Microsoft is dropped from step 1's provider list in both `*-wizard` boards, and `carbon-ms-oauth` is parked until #382.

Also (#384): the #384 frames in `*-ms-refused` now come in two kinds, sign-in off ("Set up manually" stays visible under the card, footer keeps "Change address") and sign-in on (info card, outlined "Change address" and "Set up manually" in the column under the card, one primary footer button "Sign in with Microsoft", counter "Step 2 of 4"), in light and dark. `carbon-provider` has the sign-in-on frame in light and dark. The email step's ISPDB note names the DNS records of the domain.

Also (#382): `carbon-provider`, the new first step of Add account ("Choose a provider") and everything the Graph backend adds around it: Outlook.com and Microsoft 365 sign-in, the account-type mismatch and the consent-refused returns, app-password help (iCloud shown; Gmail and Yahoo differ in steps and link), Other with the MX lookup (#384) and its Microsoft case, Update sign-in for existing Outlook.com accounts (#342), and the Outbox "may have been sent" row without "Move to Sent" on Graph. Light, with five dark frames. `carbon-ms-oauth` is no longer parked and is partly superseded by it, and `*-ms-refused` is replaced for Microsoft addresses.

Also (#523, part 2): `carbon-interface-size` and `airmail-interface-size`, the desktop-only "Interface size" setting in Settings > Appearance (100 / 115 / 125 / 150 %), the Ctrl +, Ctrl - and Ctrl 0 keys with their toast, the effect on the inbox at 100 and 150 % in a 1280x800 window (and the one-pane fall-back below 720 x scale), and the phone frames showing Appearance unchanged. Light and dark. The new things are marked with a dashed outline in the accent colour (the first board to use that convention).
