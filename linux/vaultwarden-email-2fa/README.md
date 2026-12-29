# Mandatory email 2FA in Vaultwarden

## Purpose

Let people register freely on a private Vaultwarden, but never with a password alone: every new
account asks for a code sent by email from its first login, and the method comes back if the user
turns it off.

Vaultwarden has a setting for this, **Setup email 2FA at signup**, but it has no effect on a normal
sign-up. The server tries to save the 2FA method before the new user is in the database, the
foreign key rejects it, and the error is ignored. Seen on 1.37.4, and the code is in the same order
in 1.38.0. Accounts created by an invitation are already in the database, so by the code they
should not be affected.

`vaultwarden-email-2fa.sh` works around it with four SQLite triggers:

| Trigger | What it does |
|---|---|
| `email2fa_signup` | a new user with a verified email gets email 2FA |
| `email2fa_verified` | an existing user gets it when they verify their email |
| `email2fa_keep` | if the last 2FA method is removed, email 2FA is added back |
| `email2fa_userdel` | cleans up first, so deleting a user still works |

| The user | Result |
|---|---|
| signs up | password and email code from the first login |
| removes email 2FA, has nothing else | it comes back at once |
| adds an authenticator app, then removes email | the app stays the only method |
| removes the app too | email 2FA comes back |

> ⚠️ **Unofficial change.** Vaultwarden does not know about these triggers. They live in the
> database, not in the program, so a normal update keeps them; they are lost only if an update
> rebuilds the `users` or `twofactor` table. Run `status` after each update.

## Prerequisites

- Vaultwarden on **SQLite** (`db.sqlite3`); MySQL and PostgreSQL need different triggers
- A way in as admin (`/admin`) and a recent backup
- One of:
  - **Docker**: run as root on the host, with `sqlite3` installed
  - **Home Assistant**: the *Advanced SSH & Web Terminal* add-on with **Protection mode off**, so
    that it can reach Docker

## 1. Settings in `/admin`

The triggers only choose the method. Vaultwarden still has to send the emails:

| Section | Field | Value |
|---|---|---|
| General settings | Domain URL | the real address, e.g. `https://vault.example.com` |
| General settings | Require email verification on signups | on |
| SMTP Email Settings | Host, Port, Secure SMTP, From, Username, Password | your provider, e.g. `smtp.gmail.com`, `587`, `starttls` and an app password |
| Email 2FA Settings | Enabled | on |

Press **Save**, then use **Send test email**. Go on only when it arrives, and look in the spam
folder too: from now on a missing email means a user who can't log in.

> ⚠️ **Existing users.** With verification required, anyone whose email was never verified is
> refused at the next login until they click the link they are sent. The *Verified* badge in
> **Users** can't be trusted while SMTP is off, because then it is shown for everybody.

## 2. Find the container

```bash
docker ps --format '{{.Names}}' | grep -iE 'vaultwarden|bitwarden'
```

On Home Assistant the name starts with `app_` (`addon_` on older versions), for example
`app_xxxxxxxx_bitwarden`. The examples below use `vaultwarden`.

## 3. Check

```bash
curl -fsSLO https://raw.githubusercontent.com/K3rn3l-P/sysadmin-field-notes/main/linux/vaultwarden-email-2fa/vaultwarden-email-2fa.sh
chmod +x vaultwarden-email-2fa.sh
./vaultwarden-email-2fa.sh status --container vaultwarden
```

Changes nothing. It says whether the rule is there and how many users have no 2FA.

## 4. Install, or put it back

```bash
./vaultwarden-email-2fa.sh apply --container vaultwarden
```

It stops Vaultwarden, saves a copy of the database next to it, installs the triggers in one
transaction, checks the result and starts Vaultwarden again. Expect under a minute offline. It is
safe to run twice.

If the rule went missing for a while, people may have signed up without 2FA. This also covers them:

```bash
./vaultwarden-email-2fa.sh enroll --container vaultwarden
```

Tell those users first: their next login asks for a code from their mailbox.

Without Docker, stop the service yourself and pass the file:

```bash
sudo systemctl stop vaultwarden
sudo ./vaultwarden-email-2fa.sh apply --db /var/lib/vaultwarden/db.sqlite3
sudo systemctl start vaultwarden
```

## 5. Try it

1. In a private window, sign up with an address you can read and click the link in the email.
2. Choose a master password: the code must be requested right after.
3. Log out and in again without ticking *Remember me*: it must ask again.
4. Delete the test account from `/admin` → **Users**.

## After an update

```bash
./vaultwarden-email-2fa.sh status --container vaultwarden
```

| It says | Do |
|---|---|
| `✅ Rule installed` | nothing |
| `⚠️ Rule missing` or `incomplete` | `apply`, or `enroll` if someone signed up meanwhile |
| `⚠️ Table twofactor has changed` | `remove`, so that sign-ups can't fail, then adapt the script to the new columns |

`apply` refuses to run when the table has changed.

## A user lost their mailbox

**Remove all 2FA** in `/admin` is not enough any more: email 2FA comes straight back. Either:

- the user logs in with their **recovery code** and then adds another method; or
- run `remove`, clear their 2FA in `/admin`, let them log in and add an authenticator app, then
  run `apply`.

Have every user write the recovery code on paper: **Settings → Security → Two-step login → View
recovery code**.

## Undo

```bash
./vaultwarden-email-2fa.sh remove --container vaultwarden
```

Users keep the 2FA they have, and can now turn it off. To go back to the saved copy instead, stop
Vaultwarden, replace `db.sqlite3` with the `db-before-email-2fa-*.sqlite3` file, delete
`db.sqlite3-wal` and `db.sqlite3-shm` if present, and start it. Anything saved after the copy is
lost.

> **Those copies hold the whole vault database.** Delete the old ones when all is well, and never
> commit one.

## Troubleshooting

- **`Can't read ...: run as root`**: use `sudo` and install `sqlite3`. On Home Assistant, turn off
  Protection mode in the SSH add-on and restart it.
- **`No container named ...`**: it must be running when the script starts, Home Assistant removes
  stopped containers.
- **The code never arrives**: look in spam, mark it *not spam* and add the sender to the contacts.
  The code lasts 10 minutes by default.
- **Nobody can log in, email is down**: start Vaultwarden, fix SMTP in `/admin`; as a last resort
  `remove`, then clear the user's 2FA in `/admin`.

## Checklist

- [ ] Test email received
- [ ] `status` shows `✅ Rule installed`
- [ ] Test sign-up asked for the code, twice
- [ ] Recovery codes on paper
- [ ] `status` checked after the last update

## Sources

- [Vaultwarden wiki – SMTP configuration](https://github.com/dani-garcia/vaultwarden/wiki/SMTP-Configuration)
- [Vaultwarden 1.37.4 – sign-up code](https://github.com/dani-garcia/vaultwarden/blob/1.37.4/src/api/core/accounts.rs)
- [SQLite – CREATE TRIGGER](https://www.sqlite.org/lang_createtrigger.html)
