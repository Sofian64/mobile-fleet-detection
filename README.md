# mobile-fleet-detection

<img src="docs/logo.jpeg" alt="App logo: a yellow bus with three connected phones" width="200">

iOS app that detects fleets of mobiles: phones moving together (close
positions, similar speed and heading), for example inside the same bus.

Technologies: Swift, SwiftUI, CoreLocation, MapKit (iOS 17 and later).
Everything runs inside the app (no server).

## Features

### Version 1
- **GPS**: position, speed and heading of the phone shown on screen
  ("—" when a value is unknown). Consent is asked before collection.
- **Collection**: start and stop buttons. Each collection creates a file
  `collection_YYYY-MM-DD_HH-MM-SS.csv`, visible in the Files app
  (On My iPhone > FleetDetection).
- **Naive detection**: mobiles that match over a 10 s window are grouped.
  At least 2 mobiles are needed to form a fleet.
- **Map**: one color per fleet, isolated mobiles in gray.

### Version 2
- **Outlier removal**: positions with a reported accuracy above 50 m,
  impossible jumps (above 100 km/h), duplicates and late positions are removed.
- **Missing speed and heading** are computed from the previous position.
- **Maximum accuracy**: navigation-grade GPS (combined with the motion
  sensors), "road vehicle" profile, no automatic pause, cached positions ignored,
  then a **Kalman filter** per mobile that combines position, speed and heading.
- **Fleet tracking**: each fleet keeps a stable number from one detection to the
  next; a mobile getting off is removed, a mobile getting on is added. Map colors
  are stable.
- **Background collection**: collection goes on with the screen locked or the
  app in the background, until it is stopped (blue indicator shown by iOS).

## Processing pipeline

```
GPS → CSV file (raw positions)
    → preprocessing (outliers, missing speed/heading)
    → Kalman filter
    → detection over a 10 s window
    → fleet tracking
    → map
```

### CSV file format

```
mobileId,timestamp,latitude,longitude,speed,course,accuracy
3F2A…,2026-12-11T14:03:27.512Z,49.417900,2.826100,8.30,270.0,4.2
```

`timestamp` is ISO 8601 (UTC), `speed` in m/s, `course` in degrees
(0 = north), `accuracy` in meters. An empty cell means an unknown value.

### Detection

Two mobiles **match** when, using the last position of each in the window:

| Criterion | Threshold |
|---|---|
| Distance (haversine) | ≤ 30 m |
| Speed difference | ≤ 1.5 m/s |
| Heading difference, measured on the circle (359° and 1°: 2°) | ≤ 20° |

Mobiles linked directly or through others form a fleet. Mobiles moving slower
than 2 m/s, or with an unknown heading, are ignored. The result is sorted by
identifier and depends only on position timestamps: the same set of positions
always gives the same result.

### Preprocessing and filtering

| Step | Rule |
|---|---|
| Accuracy | position removed above 50 m |
| Impossible jump | removed above 100 km/h, judged only between 1 and 10 s after the previous kept position |
| Order | duplicate or late position removed |
| Missing speed / heading | computed from the previous position (heading only beyond 2 m of movement) |
| Kalman filter | constant-velocity model on the east and north axes, position weighted by its accuracy, restarted after 10 s without data |

### Code layout

| Folder | Role |
|---|---|
| `Model/` | `MobilePosition`, anonymous identifier, screen formatting |
| `Sources/` | `PositionSource` protocol and real GPS source |
| `Collection/` | CSV format and file writing |
| `Detection/` | preprocessing, Kalman filter, detection, tracking (pure Swift, testable without an iPhone) |
| `Views/` | fleet map |

## Results

### Device trials (iPhone 15, iOS 18)

| Measure | V1 (11/12/2026, on foot) | V2 (11/12/2026, on foot, screen locked part of the time) |
|---|---|---|
| Positions | 84 in 2 min 49 s | 422 in 7 min |
| Interval between positions | 2 s on average, gaps up to 33 s | 1 s, no gap |
| Intervals ≤ 3 s (EXG-EF-01) | 74 / 83 | 421 / 421 |
| Missing speed / heading | 11 / 26 | 0 / 0 |
| Reported GPS accuracy | not recorded | median 4.2 m (3.1 to 12.9 m) |

### Automated tests

61 unit tests in `FleetDetectionTests/`, including:
- detection: fleets, isolated mobiles, thresholds, heading on the circle,
  chaining, time window, input order;
- preprocessing and computed speed/heading;
- Kalman filter: error at least halved with ±10 m of GPS noise, moving or still;
- tracking: stable numbers, mobiles getting on and off, split fleets;
- **robustness (EXG-EF-04)**: 10 buses of 3 passengers and 10 isolated mobiles,
  20% of positions removed at random (fixed seeds): 97 to 100% of fleets found,
  for a requirement of 85%.

## Known limitations

- **Single phone**: the app only sees its own position, so the map shows a
  single mobile, always isolated (gray). Detection and tracking of several
  mobiles are checked by automated tests with hand-written or seeded positions.
- **Chaining effect**: if A is close to B and B close to C, then A, B and C form
  one fleet, even if A and C are far apart.
- **Vehicles following each other**: two cars driving together are not told apart
  from a bus (EXG-F-16 not handled).
- **Bus stopped**: below 2 m/s mobiles are ignored, so a stopped bus is not
  detected, and when it moves again its fleet gets a **new number**.
- **Road vehicle profile**: iOS may snap the position to the road, which can shift
  a pedestrian on a sidewalk by a few meters.
- **Battery (EXG-EF-05)**: navigation-grade accuracy uses more energy;
  consumption has not been measured yet.
- **Collection** stops if the user closes the app from the app switcher.

## Requirements traceability

| Requirement | Status | Where |
|---|---|---|
| EXG-F-01 Position | Done (V1) | `GPSPositionSource`, `MobilePosition` |
| EXG-F-02 Speed and heading | Done (V1) | `GPSPositionSource.makePosition` |
| EXG-F-03 Start collection | Done (V1) | `GPSViewModel.start`, `CSVRecorder` |
| EXG-F-04 Stop collection | Done (V1) | `GPSViewModel.stop` |
| EXG-F-05 Send positions to aggregation | Done, inside the app (V1) | `GPSViewModel.receive` |
| EXG-F-06, F-07 Network | Not applicable (no network) | — |
| EXG-F-08 Time window | Done (V1) | `FleetDetector.detect` |
| EXG-F-09 Missing speed/heading computed | Done (V2) | `PositionPreprocessor` |
| EXG-F-10 Outliers removed | Done (V2) | `PositionPreprocessor` |
| EXG-F-11 Matching | Done (V1) | `FleetDetector.areTogether` |
| EXG-F-12 At least N mobiles | Done, N = 2 (V1) | `DetectionSettings.minFleetSize` |
| EXG-F-13 Fleet tracking | Done (V2) | `FleetTracker` |
| EXG-F-14 Mobile leaving | Done (V2) | `FleetTracker` |
| EXG-F-15 Mobile joining | Done (V2) | `FleetTracker` |
| EXG-F-16 Bus vs vehicles driving together | Not done | — |
| EXG-F-17 to F-23 Line and times | Not done (V3) | — |
| EXG-F-24 Fleet map | Done (V1, stable colors in V2) | `FleetMapView` |
| EXG-F-25 Times display | Not done (V3) | — |
| EXG-EF-01 Period ≤ 3 s | Met in the V2 trial (1 s, no gap) | `GPSPositionSource` |
| EXG-EF-02 Detection < 60 s | Not measured (single phone) | — |
| EXG-EF-03 Line identification | Not done (V3) | — |
| EXG-EF-04 Robustness (20% missing) | Met in tests (97–100%) | `RobustnessTests` |
| EXG-EF-05 Battery ≤ 5%/h | Not measured | — |
| EXG-EF-06 Consent | Done | `ContentView` (alert), iOS authorization |
| EXG-EF-07 Anonymous identifier | Done | `MobileIdentity` |
| EXG-EF-08 500 mobiles | Not measured | — |
| EXG-EF-09 iOS 17 | Done | project target |
| EXG-EF-10 Reproducibility | Done | sorting, no `Date()` in detection, seeded tests |

## Data

Bus lines and stops come from the GTFS feed of the TIC urban network
(Agglomération de la Région de Compiègne), published on
[transport.data.gouv.fr](https://transport.data.gouv.fr) under the
[Licence Ouverte v2.0](https://www.etalab.gouv.fr/licence-ouverte-open-licence/)
(feed of 4 November 2026). `tools/gtfs_to_json.py` keeps only the line shapes
and the stop order of each variant, without any timetable, in
`FleetDetection/Resources/bus_lines.json`:

```
python3 tools/gtfs_to_json.py <unzipped GTFS folder> FleetDetection/Resources/bus_lines.json
```

## Installing on an iPhone

The app is signed with a free personal team; with a free account it must be
reinstalled from Xcode every 7 days.
