# Security

Dora can click, type, open apps, read files and run commands on your Mac. Please report anything that lets a website, message, file or another program make her act without your permission.

Report it privately: [open a private report](https://github.com/rijan-rayamajhi/dora/security/advisories/new), or choose **Report a vulnerability** in the **Security** tab. Please don't open a public issue first.

Good places to look: `Policy.swift` (what needs a yes), `Hands.swift` (clicks, typing, the tool server) and `Owner.swift` (voice matching, which is a filter and not a lock).
