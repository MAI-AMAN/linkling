# Linkling

Linkling lives in your Mac's notch and eats your links. Copy a link from X, Instagram or anywhere else, press ⌥X, and he sorts it into a section.

**[See the website](https://mai-aman.github.io/linkling/)**

![Linkling hanging from the top of the page, next to a few links](pictures/linkling.png)

## What he does

- Hides in the notch with only his antenna showing. Touch it and he drops down.
- Saves the link you copied and puts it into a section, or asks you where it goes.
- Lets you add your own sections with +.
- Keeps your links on your Mac. If you connect Notion, the same sections appear there too.

## Build the Mac app

There's no download yet. You need a Mac with Apple silicon, macOS 26 and Xcode 26.

```sh
./build.sh
open Linkling.app
```

## What's in here

- `Sources`: the Mac app, including the mascot and how he eats
- `Resources`: the app's font and icons
- `docs`: the website, in plain HTML, CSS and JavaScript. Open `docs/index.html` to see it.

## Versions of the website

- `main`: one Linkling travels down the whole page as you scroll
- `dropping-mascot`: he drops from the first screen, runs the race and lands at the end
- `before-scroll`: the page before those scroll animations

Fonts and icons are credited in [CREDITS.md](CREDITS.md).
