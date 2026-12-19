# Plan

Use React Native Linking with documented HTTPS directions URLs supported by Apple Maps and Google Maps. Keep destination selection in the mission owner and encode only the address. Handle unavailable link handlers without losing the mission.

The [Google Maps URL documentation](https://developers.google.com/maps/documentation/urls/get-started) defines the cross-platform directions URL without an API key. Use the existing React Native Linking capability. No map SDK or additional dependency is needed. Sharing is explicit per action and includes only the address and locality. Production use of third-party address sharing remains subject to owner privacy approval.
