# Changelog

Releases are cut by [release-please](https://github.com/googleapis/release-please) from [Conventional Commits](https://www.conventionalcommits.org/) on `main`; new sections are added above this one automatically. The project uses [Semantic Versioning](https://semver.org/).

## [1.4.0](https://github.com/sebdanielsson/tagradar/compare/v1.3.1...v1.4.0) (2026-12-03)


### Features

* **live-activity:** CarPlay Dashboard and Smart Stack view ([#116](https://github.com/sebdanielsson/tagradar/issues/116)) ([9321f80](https://github.com/sebdanielsson/tagradar/commit/9321f80e920a446ee8203dcdafac0e772eb5ba15))
* **live-activity:** start automatically before departure ([#118](https://github.com/sebdanielsson/tagradar/issues/118)) ([8b2cfe4](https://github.com/sebdanielsson/tagradar/commit/8b2cfe46b559c68acc9d636b298c74743b3a7e1c))
* show the time to spare before a saved train leaves ([#120](https://github.com/sebdanielsson/tagradar/issues/120)) ([65375a3](https://github.com/sebdanielsson/tagradar/commit/65375a35a7a969577e0519bdaf2470f6db96e504))
* Siri shortcuts for the next train ([#119](https://github.com/sebdanielsson/tagradar/issues/119)) ([47e4e64](https://github.com/sebdanielsson/tagradar/commit/47e4e6494dd0acebccec924bb0b01acaa88b3e43))
* **widgets:** glance layouts for CarPlay and StandBy ([#117](https://github.com/sebdanielsson/tagradar/issues/117)) ([265651c](https://github.com/sebdanielsson/tagradar/commit/265651cc3ce777055628b2690cee7a950cad4b97))


### Bug Fixes

* **deps:** update dependency @upstash/redis to ^1.40.0 ([#92](https://github.com/sebdanielsson/tagradar/issues/92)) ([2744247](https://github.com/sebdanielsson/tagradar/commit/27442474aedf73e353a98751a504e98b3939e86f))
* **deps:** update dependency @upstash/redis to ^1.41.0 ([#101](https://github.com/sebdanielsson/tagradar/issues/101)) ([f22d25c](https://github.com/sebdanielsson/tagradar/commit/f22d25c5f0709085f5c7ef6ccd83243a5a79df99))
* **deps:** update dependency @upstash/redis to ^1.41.1 ([#112](https://github.com/sebdanielsson/tagradar/issues/112)) ([d73956c](https://github.com/sebdanielsson/tagradar/commit/d73956cf133f1389970556d26cc91e3e0149e8ef))
* **widgets:** pick the next saved train by departure time ([#115](https://github.com/sebdanielsson/tagradar/issues/115)) ([eeae079](https://github.com/sebdanielsson/tagradar/commit/eeae079d4c7c60822c27f7b8bac63020852ee41e))

## [1.3.1](https://github.com/sebdanielsson/tagradar/compare/v1.3.0...v1.3.1) (2026-10-23)


### Bug Fixes

* **deps:** update certifi to 2026.10.23 in rail-network lockfile ([#89](https://github.com/sebdanielsson/tagradar/issues/89)) ([479d800](https://github.com/sebdanielsson/tagradar/commit/479d8000b6bad59846f4c550cbbe6428d0130627))
* draw map routes through the stations a train passes ([#82](https://github.com/sebdanielsson/tagradar/issues/82)) ([7965770](https://github.com/sebdanielsson/tagradar/commit/796577086f0345f3ee8fae04c3975b893f91655b))
* stop map routes running past multi-track stations and back ([#84](https://github.com/sebdanielsson/tagradar/issues/84)) ([e5374e6](https://github.com/sebdanielsson/tagradar/commit/e5374e65a35abeea993f84ba162b25f87847419c))

## [1.3.0](https://github.com/sebdanielsson/tagradar/compare/v1.2.0...v1.3.0) (2026-10-17)


### Features

* support iPhone Duo (Xcode 27.1 / iOS 27.1 SDK) ([#76](https://github.com/sebdanielsson/tagradar/issues/76)) ([847b654](https://github.com/sebdanielsson/tagradar/commit/847b654c0aa5a98112dc6fc71bd75e75aede52ae))


### Bug Fixes

* iPhone Duo follow-ups (Live Activity, widgets, concentric corners) ([#79](https://github.com/sebdanielsson/tagradar/issues/79)) ([13b810a](https://github.com/sebdanielsson/tagradar/commit/13b810af60fc7d9616c63398b3e71571eb09a152))
* keep the off-screen train pill in a fixed corner of the map ([#80](https://github.com/sebdanielsson/tagradar/issues/80)) ([368b5a8](https://github.com/sebdanielsson/tagradar/commit/368b5a8e220317f2649422a3aed5f72fb0b76c69))

## [1.2.0](https://github.com/sebdanielsson/tagradar/compare/v1.1.0...v1.2.0) (2026-10-11)


### Features

* keep Live Activities current with ActivityKit push updates ([#58](https://github.com/sebdanielsson/tagradar/issues/58)) ([011ebe6](https://github.com/sebdanielsson/tagradar/commit/011ebe6c15f368712ec462a7af6b2eb6bb980dcd))
* make the selected train easy to spot on the map ([#64](https://github.com/sebdanielsson/tagradar/issues/64)) ([2ef4155](https://github.com/sebdanielsson/tagradar/commit/2ef4155cb1f2dbd57f759205e8b0e14f6f8d8f93))


### Bug Fixes

* **deps:** update dependency shapely to &gt;=2.2.0 ([#47](https://github.com/sebdanielsson/tagradar/issues/47)) ([31ab682](https://github.com/sebdanielsson/tagradar/commit/31ab682e21ec52c947d12995bd0bf309d45dcc90))
* frame the full route when opening a train without a live position ([#51](https://github.com/sebdanielsson/tagradar/issues/51)) ([2ae536f](https://github.com/sebdanielsson/tagradar/commit/2ae536fff3b1092ce3920cf701440c123b368c22))
* show the picked trip ends in the Live Activity ([#52](https://github.com/sebdanielsson/tagradar/issues/52)) ([7377837](https://github.com/sebdanielsson/tagradar/commit/7377837f76a40ee7ed24180df64eeff77001d2a5))

## [1.1.0](https://github.com/sebdanielsson/tagradar/compare/v1.0.0...v1.1.0) (2026-10-04)


### Features

* show operator, car order and train type ([#45](https://github.com/sebdanielsson/tagradar/issues/45)) ([941cf97](https://github.com/sebdanielsson/tagradar/commit/941cf978991c5f18eec5a2703080421bfd63a5c2)), closes [#37](https://github.com/sebdanielsson/tagradar/issues/37)


### Bug Fixes

* **deps:** update dependency networkx to &gt;=3.7 ([#43](https://github.com/sebdanielsson/tagradar/issues/43)) ([8072b5d](https://github.com/sebdanielsson/tagradar/commit/8072b5dfdb10125408ead72ae2a0b378fc757392))
* **deps:** update dependency pyproj to &gt;=3.8.0 ([#40](https://github.com/sebdanielsson/tagradar/issues/40)) ([dedc8a8](https://github.com/sebdanielsson/tagradar/commit/dedc8a8626ab84c7a92332fcf601970b28aae3be))
* **deps:** update dependency shapely to &gt;=2.1.2 ([#41](https://github.com/sebdanielsson/tagradar/issues/41)) ([752d95f](https://github.com/sebdanielsson/tagradar/commit/752d95f44b6282cec0aebe88cc9fdaa2647c4345))

## [1.0.0](https://github.com/sebdanielsson/tagradar/compare/v0.1.0...v1.0.0) (2026-09-19)


### ⚠ BREAKING CHANGES

* rename the app to Tågradar

### Features

* **ipad:** replace the tab layout with a sidebar, map and inspector ([#26](https://github.com/sebdanielsson/tagradar/issues/26)) ([67e5155](https://github.com/sebdanielsson/tagradar/commit/67e515535947198828a873c9bc38369ee80f723a))
* **map:** add a "Near you" section with next departures nearby ([#24](https://github.com/sebdanielsson/tagradar/issues/24)) ([e5b6ad4](https://github.com/sebdanielsson/tagradar/commit/e5b6ad48f8b8464c9f7775355f54f9ddee35113a))
* **map:** distinguish recent and major stations with different tints ([#21](https://github.com/sebdanielsson/tagradar/issues/21)) ([7f7f4c9](https://github.com/sebdanielsson/tagradar/commit/7f7f4c977c0c49b55d076e3839925be1a34a64c9))
* **map:** draw a cancelled leg of a route in red ([#16](https://github.com/sebdanielsson/tagradar/issues/16)) ([59fb5ff](https://github.com/sebdanielsson/tagradar/commit/59fb5ffe1793203c1ec9e2cc5be608ad98864e73))
* **map:** draw real track geometry instead of straight lines between stations ([#7](https://github.com/sebdanielsson/tagradar/issues/7)) ([3614bd8](https://github.com/sebdanielsson/tagradar/commit/3614bd881c7bf0ece4e24d1b6059b4abd262cdec))
* **map:** open the map near the user instead of over all of Sweden ([#31](https://github.com/sebdanielsson/tagradar/issues/31)) ([27d1cfa](https://github.com/sebdanielsson/tagradar/commit/27d1cfae105d9a4f58737314b4bc8c7fc598fad2))
* **map:** point the train marker in its direction of travel ([#15](https://github.com/sebdanielsson/tagradar/issues/15)) ([b296ff0](https://github.com/sebdanielsson/tagradar/commit/b296ff0f1543cf958396972860fb9ca5459f495f))
* **map:** show recently opened trains beside the saved ones ([#25](https://github.com/sebdanielsson/tagradar/issues/25)) ([cfec72c](https://github.com/sebdanielsson/tagradar/commit/cfec72cc3fd3f2930d3e93ffbc82f089de7b51ff))
* **map:** show stations on the map and fix sheet back-navigation ([#8](https://github.com/sebdanielsson/tagradar/issues/8)) ([b4658c4](https://github.com/sebdanielsson/tagradar/commit/b4658c45f2955425562115b97c9f98ec2497ceb4))
* **saved:** show the track on saved and recent trains ([#27](https://github.com/sebdanielsson/tagradar/issues/27)) ([6525047](https://github.com/sebdanielsson/tagradar/commit/652504752b10a2189a720cf3a157b9eba2d17191))


### Bug Fixes

* **activity:** show minutes to the next stop instead of a seconds timer ([967ddbf](https://github.com/sebdanielsson/tagradar/commit/967ddbfbd8d210da73b0fe3244cb78f36cb08750))
* **build:** stamp the widget extension with the app's build number ([b922e44](https://github.com/sebdanielsson/tagradar/commit/b922e44f5592c6b73450c3ea57d8aace6f4587dd))
* **ci:** pin an Apple Development certificate alongside the Distribution one ([#18](https://github.com/sebdanielsson/tagradar/issues/18)) ([b6b42fc](https://github.com/sebdanielsson/tagradar/commit/b6b42fcd22aa386a74458cb8a8c0e39f05a93e06))
* **ci:** resolve the simulator destination at run time ([#10](https://github.com/sebdanielsson/tagradar/issues/10)) ([3b99341](https://github.com/sebdanielsson/tagradar/commit/3b99341efd67358639e6f62cc9df53b7d7f4ddd1))
* keep the Live Activity updating in the background on cellular ([2a44052](https://github.com/sebdanielsson/tagradar/commit/2a44052a0616cfcb7af58032de501ed35cc14da3))
* **map:** keep camera and selection across a size-class change ([#23](https://github.com/sebdanielsson/tagradar/issues/23)) ([c467a37](https://github.com/sebdanielsson/tagradar/commit/c467a379c7541bfa73ec371796ff2f69358817c0))
* **map:** let the Recent tab show a saved run the way the Saved tab does ([#28](https://github.com/sebdanielsson/tagradar/issues/28)) ([1866043](https://github.com/sebdanielsson/tagradar/commit/1866043f278c88e559f774301d13f55992c5c7bd))
* **train:** keep the stop timeline connector line unbroken ([#14](https://github.com/sebdanielsson/tagradar/issues/14)) ([4d5da8a](https://github.com/sebdanielsson/tagradar/commit/4d5da8a2b870fd9baf29a0679eba2e0ecb1ef26c))


### Performance

* **map:** stop re-rendering the map and card on every position flush ([#30](https://github.com/sebdanielsson/tagradar/issues/30)) ([dd41e78](https://github.com/sebdanielsson/tagradar/commit/dd41e781e1bcb0413126905a6e5beadc6e17feb9))


### Miscellaneous

* **release:** prepare the App Store listing for 1.0.0 ([3132bc9](https://github.com/sebdanielsson/tagradar/commit/3132bc9d497973e84b72da68a8f572bcb71d525f))
* rename the app to Tågradar ([29af294](https://github.com/sebdanielsson/tagradar/commit/29af29470d05108731011842946019dc78a64f74))

## 0.1.0 (2026-09-05)

Initial development, before automated releases.

### Features

- Live map of all trains in Sweden with SSE updates and polling fallback.
- Train detail with all stops, planned/estimated/actual times, delays, deviations and traffic messages.
- Search by train number and date; station departure and arrival boards.
- Saved trains with live status, optionally limited to the stations where you board and get off.
- Local notifications for saved trains: delays, cancellations, track changes, arrival and a departure reminder, with a map attachment.
- Live Activities for followed trains (Lock Screen and Dynamic Island), refreshed in the background about once a minute via background URLSession wake-ups, with a self-running countdown, progress bar and upcoming stops.
- Home Screen and Lock Screen widgets: saved train and station departures.
- Background app refresh keeps notifications, Live Activities and widgets updated when iOS allows it.
- Icon Composer app icon in Trafikverket red with dark, clear and tinted appearances; original train glyph.
- Privacy policy, App Store submission checklist and screenshot script.
- iPhone and iPad layouts using iOS 26 Liquid Glass.
- `TrafikverketKit` Swift package with a typed request builder and models for the Trafikverket Open API.
