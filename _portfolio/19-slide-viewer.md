---
title: "Slide Viewer: Offline PPT & PPTX Reader"
excerpt: "An offline-first Android PowerPoint (.ppt & .pptx) viewer built with Kotlin, Jetpack Compose, and a custom zero-dependency OOXML & binary BIFF parser.<br/><img src='/images/slide-viewer-icon.png' width='100' style='border-radius:10px; margin-top:10px;'>"
collection: portfolio
---

## Project Overview
**Slide Viewer** (`com.ppt.presentation.viewer.pptx.reader.slides.free`) is a fast, privacy-first PowerPoint presentation viewer for Android supporting both modern `.pptx` (OOXML) and legacy `.ppt` (binary OLE2/BIFF) files completely offline on the device.

Instead of relying on heavy third-party office suites or cloud conversion APIs, Slide Viewer features a custom pure-Kotlin parsing engine (`:pptx` module) paired with a native Android `Canvas` rendering pipeline (`SceneRenderer`), delivering crisp vector shapes, gradients, tables, charts, embedded images, and instant full-text slide search with zero server dependency.

---

## Key Features & Architecture

### 1. Custom Pure-Kotlin Parsing Engine (`:pptx` Module)
*   **Zero Runtime OOXML Dependencies:** Implements a custom `ZipReader`, `OpcPackage` relationship resolver, and streaming `XmlPullReader` over `SeekableSource` to parse `.pptx` archives with minimal memory overhead.
*   **Theme, Master & Slide Resolution:** Full `PresentationParser` and `Theme` color/style inheritance pipeline, plus `ChartParser` for rendering embedded PowerPoint charts.
*   **Legacy `.ppt` Binary Support:** Custom OLE2 `CompoundFile` reader and `PptParser` that extracts structured slide outlines from pre-2007 PowerPoint Document streams.

### 2. Native Canvas Rendering & Viewer Experience
*   **Hardware-Accelerated Scene Renderer:** Translates parsed `SlideScene` models (shapes, paths, fills, gradients, strokes, tables, text runs, and images) directly onto Android `Canvas`.
*   **Interactive Slide Navigation:** Smooth `SlidePagerView` with pinch-to-zoom, thumbnail strip, go-to-slide dialog, presentation mode, keep-screen-on toggle, and full-text slide search (`DeckSearch`).
*   **On-Device PDF Export:** Built-in `PdfExporter` converts entire presentations to shareable PDF documents locally.

### 3. Privacy-First Storage & Performance
*   **Storage Access Framework (SAF):** Uses Android's system file and folder pickers (`DocumentFile`) with zero broad storage permissions—users explicitly control which files and folders the app can access.
*   **Baseline Profile Optimization:** Includes a dedicated `:baselineprofile` module for Ahead-of-Time (AOT) compilation of critical startup and rendering paths.
*   **GDPR/EEA Consent Compliance:** Integrates Google AdMob with Google User Messaging Platform (UMP) consent management.

---

## Technical Stack
*   **Languages:** Kotlin (JVM 17)
*   **UI & Frameworks:** Jetpack Compose, Material 3, AndroidX Core Splashscreen, DocumentFile (SAF)
*   **Core Engine:** Custom OOXML & OLE2/BIFF Parsers, Android Canvas Graphics, On-Device PDF Document API
*   **Performance & Monetization:** AndroidX Baseline Profile, Google AdMob, Google UMP SDK

---

## Links & References
*   **Google Play Store:** [Slide Viewer on Google Play](https://play.google.com/store/apps/details?id=com.ppt.presentation.viewer.pptx.reader.slides.free)
*   **Privacy Policy:** [Slide Viewer Privacy Policy](/slide-viewer-privacy/)
