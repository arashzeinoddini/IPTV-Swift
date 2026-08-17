is ver This is a Kotlin Multiplatform project targeting Android.

* [/shared](./shared/src) is for the code that will be shared between all targets in the project.
  The most important subfolder is [commonMain](./shared/src/commonMain/kotlin). If preferred, you
  can add code to the platform-specific folders here too.

### Build and Run Android Application

To build and run the development version of the Android app, use the run configuration from the run widget
in your IDE's toolbar or build it directly from the terminal:
- on macOS/Linux
  ```shell
  ./gradlew :androidMobileApp:assembleDebug
  ```
- on Windows
  ```shell
  .\gradlew.bat :androidMobileApp:assembleDebug
  ```

### Build and Run Android TV Application

To build and run the development version of the Android TV app:
- on macOS/Linux
  ```shell
  ./gradlew :androidTVapp:assembleDebug
  ```
- on Windows
  ```shell
  .\gradlew.bat :androidTVapp:assembleDebug
  ```

---

Learn more about [Kotlin Multiplatform](https://www.jetbrains.com/help/kotlin-multiplatform-dev/get-started.html)…
