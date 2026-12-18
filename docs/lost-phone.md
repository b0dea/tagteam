# If the phone is lost or stolen

The phone can steer agents that run in auto mode on the Mac, on every Claude account signed in to the app. With the remote shell set up it also holds an SSH key for a shell on the Mac, and if the ChatGPT app is paired with the Mac it can drive the Mac's desktop through Codex Computer Use. Do these in order. The first three close the dangerous paths.

1. **Find My:** mark the phone as lost, or erase it.
2. **Tailscale** (personal tailnet admin console › Machines): remove the phone. The Mac's sshd only accepts the phone's Tailscale address, so this narrows the door; step 3 closes it, because the key is the control.
3. **On the Mac:** `sudo rm /etc/ssh/authorized_keys/<you>` (the phone's key is the only one in it).
4. **claude.ai, once per account that was signed in on the phone** (Settings › Account): remove the device, or sign out everywhere. For a Team seat an Owner can do the same.
5. **ChatGPT:** on the Mac, ChatGPT app › Settings › Connections › Devices that can control this Mac: remove the phone. Then sign out of all sessions on chatgpt.com. Signing out alone does not remove a pairing.
6. **Pushover:** sign in at pushover.net and remove the lost phone from your devices, then sign the new phone in to the app. The keys on the Mac stay as they are. Someone holding the phone can read old alerts, not send new ones.

## Before it happens

- iPhone: passcode, Face ID, Stolen Device Protection and Find My on.
- Lock the apps that can reach the Mac behind Face ID: long-press the Claude, ChatGPT and Termius icons › Require Face ID. An unlocked phone in someone's hand then still can't open them. Pushover only shows alerts; if you lock it too, use plain Require Face ID, because Hide stops its notifications.
- The ChatGPT pairing reaches further than Claude's Remote Control: it can start new tasks in any project, and with Computer Use on it can drive desktop apps. In ChatGPT app › Settings › Connections on the Mac, keep Computer Use off for the connection unless you need it from the phone.
- The SSH key lives in the Secure Enclave (Blink or Termius), so it can't be copied off the phone and needs Face ID each time.
- Optional: on your own accounts turn on **Require trusted devices** (claude.ai › Settings › Account). Remote Control then needs an enrolled device and a sign-in under 18 hours old, refreshed with Face ID. On a Team seat only the Owner can turn it on.
- Do a dry run once: find each of the six screens above.
