import BoundProbe
import Foundation

public func sample(_ service: Service, settings: ProbeSettings) -> Sample {
    guard service.connected else { return .unavailable("No network address") }
    var rate = 0.0
    var source = [CChar](repeating: 0, count: 128)
    var error = [CChar](repeating: 0, count: 256)
    let result = measure_download(service.device, settings.url, settings.bytes,
                                  &rate, &source, source.count, &error, error.count)
    return result == 0 ? .measured(rate, String(cString: source)) : .unavailable(String(cString: error))
}
