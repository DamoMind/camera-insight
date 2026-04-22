# 📷 Camera Insight

An AI-powered iOS camera app that observes your world and provides real-time insights through multiple analysis modes.

## Features

### 🎯 Analysis Modes
| Mode | Description |
|------|-------------|
| 👁 Bystander | Spots unconscious habits and blind spots you miss |
| 🛡 Safety | Identifies hazards and safety risks in your environment |
| 🔍 Person Finder | Finds a target person by matching a reference photo |
| 🎯 Focus Coach | Tracks your attention and flags distractions |
| 💭 Emotion Reader | Reads emotional signals and body language |
| 💪 Fitness Coach | Analyzes posture, form, and movement |
| 🎬 Movie Buddy | Watches shows with you — commentary, predictions, reactions |
| 🎮 Game Buddy | Real-time strategy tips while you play |
| 🌍 Env Scout | Continuous environment scanning while moving |

### 🎙 Voice Conversation
Talk to the AI about what it sees. After any insight, tap the mic and ask follow-up questions — the AI responds with context from recent observations.

### 📸 Camera Controls
- Front/back camera toggle
- 0.5x / 1x / 2x zoom (like native iOS camera)
- Smart frame capture with per-mode intervals

### 🔊 Text-to-Speech
- iOS native TTS (offline)
- Azure Neural TTS (natural voice, optional)
- Auto-read mode with intelligent queue management
- Speed control (1x / 1.5x / 2x)

## Requirements

- iOS 17.0+
- Xcode 16+
- An AI API endpoint (Vertex AI Gemini or Azure OpenAI)

## Setup

1. Clone the repo
2. Copy `CameraInsight/Resources/Secrets.example.plist` to `CameraInsight/Resources/Secrets.plist`
3. Fill in your API keys:
   - **Vertex Gemini**: Any OpenAI-compatible proxy pointing to Gemini models
   - **Azure OpenAI**: Your Azure OpenAI resource endpoint and key
   - **Azure TTS** (optional): For neural voice synthesis
4. Open `CameraInsight.xcodeproj` in Xcode
5. Select your Development Team in Signing & Capabilities
6. Build and run on a physical device (camera required)

## Architecture

```
CameraInsight/
├── App/                    # App entry point
├── Models/
│   ├── AnalysisMode.swift  # All 9 analysis modes with prompts & configs
│   └── AnalysisResult.swift
├── Services/
│   ├── AIConfig.swift      # API config loader (from Secrets.plist)
│   ├── CameraService.swift # AVFoundation camera + zoom control
│   ├── GeminiService.swift # Vision AI analysis (OpenAI-compatible API)
│   ├── ConversationService.swift  # Multi-turn voice conversation
│   ├── SpeechRecognitionService.swift  # Apple Speech STT
│   ├── SessionManager.swift  # Orchestrates camera → AI → TTS
│   └── TTSService.swift    # iOS native + Azure Neural TTS
└── Views/
    ├── CameraView.swift    # Main camera UI with controls
    ├── ModeSelectorView.swift  # Mode grid selector
    ├── SettingsView.swift   # Provider & language settings
    ├── TimelineView.swift   # Session history viewer
    └── ContentView.swift    # Tab navigation
```

## How It Works

1. Camera captures frames at mode-specific intervals (2-15 seconds)
2. Frames are sent to a vision AI model (Gemini or GPT-4o) with mode-specific prompts
3. AI returns structured JSON: scene description, observations, and proactive alerts
4. Noteworthy insights are displayed as overlays and optionally spoken via TTS
5. Voice conversation allows follow-up questions with full observation context

## Privacy

- All processing happens via your own API keys — no data is sent to third parties
- Camera frames are processed in-memory and optionally saved as thumbnails locally
- No analytics, no tracking, no telemetry

## License

MIT
