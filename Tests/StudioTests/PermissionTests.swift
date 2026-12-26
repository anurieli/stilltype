import Testing

@testable import Studio

struct PermissionTests {
  @Test func enablingAccessibilityClearsApprovalsLeftByAnOlderBuild() {
    let request = PermissionRequest("Accessibility", access: false)
    #expect(request.reset == ["Accessibility", "ListenEvent"])
    #expect(request.anchor == "Accessibility")
  }
  @Test func keyboardAsksForAccessibilityWhileThatIsMissing() {
    #expect(
      PermissionRequest("Keyboard", access: false)
        == PermissionRequest("Accessibility", access: false))
  }
  @Test func keyboardAsksForInputMonitoringOnceAccessibilityWorks() {
    let request = PermissionRequest("Keyboard", access: true)
    #expect(request.reset == ["ListenEvent"])
    #expect(request.anchor == "ListenEvent")
  }
  @Test func neverClearsAWorkingAccessibilityApproval() {
    #expect(PermissionRequest("Accessibility", access: true).reset.isEmpty)
  }
  @Test func microphoneIsNeverReset() {
    let request = PermissionRequest("Microphone", access: false)
    #expect(request.reset.isEmpty)
    #expect(request.anchor == "Microphone")
  }
}
