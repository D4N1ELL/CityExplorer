# unfog (CityExplorer)

unfog is an iPhone app that turns your city into a map you uncover by walking.

The map starts covered in fog. As you walk, the app records where you have been and clears the fog along your path. Over time you see which parts of your city you know and which you have never visited, with an explored percentage for every district, city and country.

## Features

- **Fog-of-war map:** the fog clears only where you have actually walked, including in the background.
- **Cities and districts:** see how much of each place you have explored, as a share of its real area.
- **Statistics and achievements:** distance, explored area, streaks and 24 achievements.
- **Share cards:** an image of your explored city to send to friends.
- **Map themes:** Stone, Parchment and Night.
- **Your data stays on your phone:** no account, no server. You can export your history as GPX or GeoJSON, or delete it at any time.
- Available in English and Romanian, with Dark Mode.

## How it works, briefly

The world is divided into small triangles, about 40 m per side. Each GPS fix is checked (accuracy, speed, duplicates) and the triangles you pass through are saved as discovered. The fog is drawn everywhere except over those triangles.

## Requirements

- iOS 27, iPhone
- Xcode with the iOS 27 SDK

## Running

Open `CityExplorer.xcodeproj` in Xcode and run it on a simulator or an iPhone. Allow location access when asked.

To run the tests from the project folder:

```sh
swift test
```

## About

Developed as a master's project at the Technical University of Moldova (FCIM), Chișinău.
