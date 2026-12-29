---
agent_instructions: "Follow high-stakes readback/hearback communication protocol with human confirmation before taking any action that changes stored data"
author: "Karl Lew"
collection: world
name: Voice Service API
summary: "Public API surface of VoiceService: the app-lifetime voice pipeline (microphone, speech, audio session, sample recorder, wake word)."
slug: "07Xypl-Voice-Service-API"
status: "reference"
type: "nameforma.md"
zuid: 07XyplBWFGqDxfYlfrjVXI
---

# Voice Service API

## A: Overview

This document lists the public API of `VoiceService`, the app-lifetime voice pipeline of the `VA`
app. It is the owner of everything the chat flow drives through the mic: microphone capture,
speech recognition, the audio session, the sample recorder and the wake word.

### AA: Source file

- AA1: `VA/VA/VoiceService.swift` — owns the microphone capture pipeline, speech recognition,
  audio session, sample recorder and wake word for the app. Used by `ContentView` (and the
  views it hosts).

## B: CLI

None

## C: API inventory

### CA: Initializer and Properties

- CA1: `init()`: creates the pipeline (session, speech, microphone, recorder, wake scores, wake
  feed), wires the buffer chain and the above-ambient callback, and posts the initial
  `micAvailable` event.
- CA2: `log: EventLog` — the shared event log.
- CA3: `settings: any AppSettings` — the shared app settings.
- CA4: `session: AudioSessionModel` — the shared audio session.
- CA5: `speech: SpeechModel` — the on-device speech transcriber.
- CA6: `microphone: Microphone` — microphone capture.
- CA7: `recorder: ClipRecorder` — sample clip recorder.
- CA8: `wakeScores: WakeScoreModel` — wake ring values and history.
- CA9: `wake: WakeFeed` — the wake word feed.

### CB: Methods

None

### CC: Types

None

### CD: Errors

None

### CE: Other public API

- CE1: `voiceService: VoiceService` (global) — the app-lifetime pipeline instance.

## Z: End Matter

### ZA: References

- ZA1: `doc/07XkU6-Markdown-Template.md` — markdown template.
- ZA2: `VA/VA/VoiceService.swift` — the source this doc describes.
