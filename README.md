# Halfstub

A door app for small venues: hold up a ticket, the phone tears it, and the other doors know that it is used.

[![The film: the same ticket is held up at two doors, and only the first one tears it](media/preview.webp)](https://github.com/Khaled-Karam-DEV/halfstub/raw/main/media/halfstub.mp4)

*Press it to download the whole film: 31 seconds with sound, 7 MB.*

![Halfstub: the ticket app for small venue doors](media/cover.png)

**[Try the demo in your browser](https://halfstub.vercel.app)**, no camera and no sign-up. The evening and its guests are invented, and nothing is kept.

## At a glance

| | |
| --- | --- |
| **For** | Small theatres, folk clubs, school halls: two doors, a list of names, and no ticket company |
| **The problem** | A ticket is a picture on a phone, so it can be sent to six friends. And the hall has bad internet |
| **Runs on** | Android. The web version is for trying it out |
| **Built with** | Flutter and Dart. Supabase (Postgres) only for doors that are far apart |
| **Tested** | The rules, the screens, the encrypted line, random evenings with cut lines and full disks, a real Postgres, the main path in Chrome |

## What is in it

- **The ticket is the screen.** A whole ticket waits. When a guest is in, it tears along its holes and the stub falls. A used one is already torn, the room goes dark, and it says which door and when.
- **Make an evening** by pasting names and seats, up to 2,000. Each guest gets a ticket with a code. You send it yourself, as a picture of the screen or as the six letters. One press copies the whole list.
- **A second door joins** by reading a code from the first phone, over the same Wi-Fi or a hotspot. No internet and no account.
- **One phone keeps the box.** The other doors ask it about every ticket, so two doors at the same moment get one yes and one no.
- **The line breaks?** The door says that it is alone, and goes on from its own list. When it is back, the doors compare. If two of them let the same ticket in meanwhile, "Let in twice" shows the guest, both doors and both times.
- **Another roll each night.** The organiser picks a colour, so a ticket from Friday looks wrong on Saturday from far away.
- **No code to scan?** Look the guest up by name or seat, or type the six letters.
- **Doors in different places** can meet on a server, with a door code. The door never waits for it.
- **A demo without a camera or sign-up:** an invented evening with two doors. Cut the line between them and let one ticket in twice.

## Run it

You need Flutter 3.44.

```sh
flutter pub get
flutter run              # an Android phone or emulator
flutter run -d chrome    # the web version, starts with the demo
```

This is the whole app for one venue. It needs no server and no keys.

### With a server

Only for doors that are not in one network. On this computer it needs Docker and Node.

```sh
npx supabase start       # prints its address and its publishable key
cp .env.example .env     # and fill in the two values
flutter run --dart-define-from-file=.env
```

From an Android emulator, this computer is `http://10.0.2.2:55451`. Both values are public. The app refuses to start with a secret key.

A project of your own on Supabase needs the migration (`npx supabase login`, `npx supabase link`, `npx supabase db push`) and **anonymous sign-ins switched on**, because phones sign in without an e-mail. Do not push `config.toml`, it is for this computer.

## The database

One migration in `supabase/migrations`. The app can't read or write a table. It calls eight functions that check who is asking.

- One row for each torn ticket, so a second one can't be written. It is kept as "let in twice" instead.
- A tear is never changed. Only removing the whole evening takes it away.
- Every tear has an id made on the phone. Sent twice, it is there once.
- Door codes are stored as hashes. After ten wrong ones, that account waits up to an hour.
- Only the phone that made an evening can remove it or make a new door code. A new code cuts off everybody who used the old one.

## Tests

```sh
dart run tool/check.dart             # format, analyze, unit and widget tests, a guard against secrets, the web build
dart run tool/check.dart database    # the migration and its rules on an empty Postgres (Docker)
dart run tool/check.dart browser     # the main path in Chrome (chromedriver)
dart run tool/check.dart server      # the app's own client against a whole local Supabase
dart run tool/check.dart apk         # the Android release build
```

All of them except `server` run on GitHub too. `film/shoot.dart` films the real app picture by picture, out of a widget test.

## Good to know

- **Two doors that can't hear each other can let the same ticket in.** The app does not prevent that, it tells you afterwards. Nobody can prevent it without a connection.
- **Doors joined through the server do not ask first.** They hear of a torn ticket some seconds later, so two of them can let the same ticket in, even with internet. Doors on one Wi-Fi do ask first.
- **It was never tested on real phones.** It ran on an Android emulator, in Chrome and in tests. Two phones on one Wi-Fi, and a real camera in a dark hall, were not tried.
- Many guest networks keep phones apart. Then use a hotspot.
- No iPhone version was built or tested.
- There is no undo. A ticket that was torn by mistake stays torn, and the staff decide.
- An evening belongs to the phone that made it. There is no backup and no way to move it. If that phone breaks, the other doors go on alone.
- Whoever has a door code, or a picture of the code on the first phone, can see the guests, tear tickets and fill the list of double entries. Show them to your own people only. The code on the first phone can't be changed during an evening.
- If a phone could not save, and the answer of the box was lost too, keep that evening open until the ticket was scanned again. After closing it, the guest shows as used and the staff must decide.
- If the app is killed in the moment after such a ticket was refused, "Let in twice" can show an entry that did not happen.
- Up to eight doors with one box, and fifty with a server. The server side was run on a local Supabase only.
- Tickets are not signed. Six letters are enough against guessing at a door with people at it, not for a stadium.
- In a browser nothing is kept, and phones can't join it.
- Codes are read on the phone with Google's ML Kit, which may send Google figures about its own performance.
- The font has Latin letters. On the web, names in other alphabets may show as boxes.
- A release build is signed with the debug key of the computer that made it. That is for trying out, not for a store.
- The evening, the hall and everybody in it are invented.
- There is no licence yet, so the code is here to read.

## Other people's work

- [Anybody](https://github.com/Etcetera-Type-Co/Anybody), The Anybody Project Authors, SIL Open Font License 1.1 (`assets/fonts/OFL.txt`).
