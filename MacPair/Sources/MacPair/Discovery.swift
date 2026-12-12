import Foundation

@MainActor final class Discovery: NSObject, ObservableObject, @preconcurrency NetServiceBrowserDelegate, @preconcurrency NetServiceDelegate {
    struct Found: Identifiable { let id: String; let name: String; let host: String; let port: Int }
    @Published var found: [Found] = []
    private let browser = NetServiceBrowser()
    private var services: [NetService] = []
    func start() { browser.delegate = self; browser.searchForServices(ofType: "_ssh._tcp.", inDomain: "local.") }
    func stop() { browser.stop(); services.forEach { $0.stop() }; services.removeAll() }
    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        services.append(service); service.delegate = self; service.resolve(withTimeout: 5)
    }
    func netServiceDidResolveAddress(_ sender: NetService) {
        guard let host = sender.hostName else { return }
        let id = sender.domain + sender.name
        found.removeAll { $0.id == id }
        found.append(.init(id: id, name: sender.name, host: host.hasSuffix(".") ? String(host.dropLast()) : host, port: sender.port))
    }
    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        found.removeAll { $0.id == service.domain + service.name }
    }
}
