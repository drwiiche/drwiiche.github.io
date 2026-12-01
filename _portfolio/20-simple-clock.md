---
title: "Simple Analog Clock: Widget"
excerpt: "A customizable analog clock app and Android home screen AppWidget built with Kotlin, Jetpack Compose, Material 3, and high-resolution Canvas rendering.<br/><img src='/images/simple-clock-icon.png' width='100' style='border-radius:10px; margin-top:10px;'>"
collection: portfolio
---

## Project Overview
**Simple Analog Clock: Widget** (`simple.analog.clock.widget`) is an Android clock application and customizable home screen widget built with **Kotlin** and **Jetpack Compose**. It combines a live luxury-inspired analog clock studio with an `AppWidgetProvider` that renders crisp 512×512 clock faces directly onto the user's home screen.

---

## Key Features & Architecture
*   **Home Screen AppWidget (`AnalogClockWidgetProvider`):** Renders custom 512×512 bitmaps via Android `Canvas` and `RemoteViews`, automatically responding to `APPWIDGET_UPDATE`, `TIME_SET`, and `TIMEZONE_CHANGED` broadcasts with configurable tap actions (open app, alarm, or custom).
*   **Curated Theme Presets (`ClockThemePreset`):** Includes multiple watchmaking-inspired presets (*Minimal Dark*, *Swiss Sapphire*, *Royal Gold*, *Rose Gold Atelier*, *Chrono Platinum*, *Submariner Emerald*, *Monaco Blue*, *Tourbillon Carbon*, *Speedmaster Panda*) alongside custom dial styles, hand colors, and date positions.
*   **Fullscreen Desk Clock Mode:** Dedicated `FullscreenDeskClockScreen` for bedside or desk use with clean, distraction-free typography and smooth hand animation.
*   **Local-First Preferences:** Persists all user customizations locally on-device using `ClockPreferences` and `DataStore`.

---

## Technical Stack
*   **Languages:** Kotlin
*   **UI & Frameworks:** Jetpack Compose, Material 3, Android AppWidget (`RemoteViews`), Android Canvas Graphics
*   **Storage & Monetization:** Jetpack DataStore / SharedPreferences, Google AdMob

---

## Links & References
*   **Google Play Store:** [Simple Analog Clock: Widget on Google Play](https://play.google.com/store/apps/details?id=simple.analog.clock.widget)
*   **Privacy Policy:** [Simple Analog Clock: Widget Privacy Policy](/simple-clock-privacy/)
