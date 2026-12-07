import Foundation

// Pure readiness logic extracted so it can be unit-tested without standing
// up SwiftUI state.
enum OnboardingStep {
    case accessibility
    case hotkey
    /// Hover master toggle + modifier picked (not "disabled").
    case hoverConfig
    /// Screen Recording permission — only required when the user wants
    /// OCR fallback. Callers pass `ocrEnabled: false` to bypass.
    case screenRecording
}

enum OnboardingReadiness {
    static func stepReady(
        _ step: OnboardingStep,
        accessibilityTrusted: Bool,
        hotkeyBound: Bool,
        hoverEnabled: Bool = false,
        hoverModifier: String = "",
        ocrEnabled: Bool = false,
        screenRecordingGranted: Bool = false
    ) -> Bool {
        switch step {
        case .accessibility:
            return accessibilityTrusted
        case .hotkey:
            return hotkeyBound
        case .hoverConfig:
            return hoverEnabled && hoverModifier != "disabled" && !hoverModifier.isEmpty
        case .screenRecording:
            // Only gates progress when the user opted into OCR.
            return !ocrEnabled || screenRecordingGranted
        }
    }

    /// Two-step readiness for the Setup tab's "all-set" indicator. Hover is
    /// surfaced separately because a write-only user should still see
    /// "all set" when accessibility + hotkey are in place.
    static func allReady(
        accessibilityTrusted: Bool,
        hotkeyBound: Bool
    ) -> Bool {
        return stepReady(.accessibility, accessibilityTrusted: accessibilityTrusted, hotkeyBound: hotkeyBound)
            && stepReady(.hotkey, accessibilityTrusted: accessibilityTrusted, hotkeyBound: hotkeyBound)
    }
}
