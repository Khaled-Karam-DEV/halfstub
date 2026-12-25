# Halfstub

A door app for small venues. Connected doors tear each ticket once. A door that is cut off goes on, and compares later.

[![The film: a ticket is torn on the screen of a phone](media/preview.webp)](https://github.com/Khaled-Karam-DEV/halfstub/raw/main/media/halfstub.mp4)

This repository is being built. The app starts on an invented evening at an invented theatre, with no keys and no account:

```
flutter run
```

The checks, on your own computer. The second line adds what else runs on GitHub: the database rules (needs Docker), the main path in a real Chrome, and the Android release build.

```
dart run tool/check.dart
dart run tool/check.dart database browser apk
```
