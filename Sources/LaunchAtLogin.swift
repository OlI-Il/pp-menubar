import ServiceManagement

enum LaunchAtLogin {
    static var status: SMAppService.Status { SMAppService.mainApp.status }

    static func toggle() throws {
        let service = SMAppService.mainApp
        switch service.status {
        case .enabled:
            try service.unregister()
        case .requiresApproval:
            SMAppService.openSystemSettingsLoginItems()
        default:
            try service.register()
            if service.status == .requiresApproval {
                SMAppService.openSystemSettingsLoginItems()
            }
        }
    }
}
