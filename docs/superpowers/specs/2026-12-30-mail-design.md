# Mail: design

Asked for by Jesse on 2026-12-30: "let's make an email client too". Read as a Mail screen inside the Colony app. The choices below were made while building it and are open to change.

## Intent

Read, answer and clear your mail without leaving Colony, as fast as the rest of the app, and without your mail reaching anything that is not you.

## What it does

- Any number of accounts over IMAP and SMTP: Gmail and Google Workspace, iCloud, Fastmail and Yahoo by name, others by server. They sign in with an app password.
- Inbox, Starred, Sent, Archive and Drafts, as conversations. Search over what is kept here.
- Read, star, archive, trash, reply, reply to all, forward, attach and save files. All of it from the keyboard.
- Archive and trash can be taken back for five seconds, and a sent message for ten.

## What it keeps to

- **Never in the log.** Colony's log is permanent, and agents and the phone viewport read it. Mail has a database of its own in `~/.colony/mail`, which only your user can open. The mail crate does not depend on the log.
- **No agent reads mail.** Nothing here gives mail to a model. Letting one in is a decision of its own, because a message is text from a stranger that a model might follow.
- **Only you send.** There is no way to send except a request from the app.
- **Opening a message tells its sender nothing.** The daemon takes out scripts, forms and everything that loads from the web. The app's web view then allows neither.
- **Never sent twice.** If the daemon stops while it hands a message over, the message comes back as a draft that says to look in Sent.
- **The app still contacts no host.** The daemon does, and only the servers of your accounts, over TLS.

## How it works

`colony-shell/crates/colony-mail` holds the engine. `colonyd` serves it on the ADE socket as `mail_` methods, listed in `service.rs`. One task per account syncs, waits for news with IMAP IDLE, and tells the server what you did. What you do shows here first, and stands until the server knows.

The app's `Mail` has two connections of its own: one for requests and one for `mail_wait`, which is answered when something changed.

## Limits

- The newest 500 messages of each folder are kept. Search does not reach further.
- Microsoft accounts do not work. They take no passwords from mail programs, only OAuth, which needs an app registration.
- Pictures from the web are always left out. There is no button to load them.
- The copy on disk is not encrypted beyond FileVault.

## Approaches

1. **An engine in the daemon with a private copy (chosen).** Every screen is instant, and mail arrives with the app closed.
2. The app talks to the servers itself. It breaks the rule that the app contacts no host, and sends nothing once it is closed.
3. Gmail's API. Labels and search would be exact, but it is one service only and needs Google's review.
