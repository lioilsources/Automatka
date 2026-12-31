// Throwaway POC pro Fázi 0, bod 3: ověří na reálných hodinkách bez iPhonu v dosahu
// GPS fix, anonymní session, spárování a POST rpc/check_in. Není to základ Fáze 2.
//
// Vložit do nového Xcode projektu (watchOS App, bez companion iOS appky),
// doplnit url + key a do Info.plist přidat NSLocationWhenInUseUsageDescription.

import CoreLocation
import SwiftUI

private let url = "https://<REF>.supabase.co"
private let key = "sb_publishable_..."

@main
struct AutomatkaWatchPOCApp: App {
  var body: some Scene { WindowGroup { ContentView() } }
}

@MainActor
final class Model: NSObject, ObservableObject, CLLocationManagerDelegate {
  @Published var log = "Připraveno"
  @Published var token = UserDefaults.standard.string(forKey: "token")
  private let manager = CLLocationManager()
  private var waiting: CheckedContinuation<CLLocation, Error>?

  override init() {
    super.init()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyBest
  }

  private func call(_ path: String, _ body: [String: Any], bearer: String?) async throws -> Any? {
    var req = URLRequest(url: URL(string: url + path)!)
    req.httpMethod = "POST"
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.setValue(key, forHTTPHeaderField: "apikey")
    if let bearer { req.setValue("Bearer \(bearer)", forHTTPHeaderField: "Authorization") }
    req.httpBody = try JSONSerialization.data(withJSONObject: body)
    let (data, response) = try await URLSession.shared.data(for: req)
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard status < 300 else {
      throw NSError(domain: "http \(status)", code: status, userInfo: [
        NSLocalizedDescriptionKey: String(data: data, encoding: .utf8) ?? "",
      ])
    }
    return data.isEmpty ? nil : try JSONSerialization.jsonObject(with: data)
  }

  func pair(_ code: String) async {
    do {
      let auth = try await call("/auth/v1/signup", [:], bearer: nil) as? [String: Any]
      guard let jwt = auth?["access_token"] as? String else { log = "Bez tokenu"; return }
      let result = try await call(
        "/rest/v1/rpc/pair_device", ["p_code": code, "p_platform": "watchos"], bearer: jwt)
      log = String(describing: result)
      UserDefaults.standard.set(jwt, forKey: "token")
      token = jwt
    } catch { log = error.localizedDescription }
  }

  func checkIn(placeId: String) async {
    guard let token else { return }
    do {
      let started = Date()
      manager.requestWhenInUseAuthorization()
      let location = try await withCheckedThrowingContinuation { c in
        waiting = c
        manager.requestLocation()
      }
      let fix = Date().timeIntervalSince(started)
      let result = try await call(
        "/rest/v1/rpc/check_in",
        [
          "p_place_id": placeId, "p_kind": "arrive",
          "p_lat": location.coordinate.latitude, "p_lng": location.coordinate.longitude,
        ],
        bearer: token)
      log = "fix \(Int(fix)) s, ±\(Int(location.horizontalAccuracy)) m\n\(String(describing: result))"
    } catch { log = error.localizedDescription }
  }

  nonisolated func locationManager(_ m: CLLocationManager, didUpdateLocations l: [CLLocation]) {
    guard let first = l.first else { return }
    Task { @MainActor in waiting?.resume(returning: first); waiting = nil }
  }

  nonisolated func locationManager(_ m: CLLocationManager, didFailWithError e: Error) {
    Task { @MainActor in waiting?.resume(throwing: e); waiting = nil }
  }
}

struct ContentView: View {
  @StateObject private var model = Model()
  @State private var code = ""
  // Doplnit id místa ze seedu nebo z `places`.
  private let placeId = "00000000-0000-0000-0000-00000000b003"

  var body: some View {
    ScrollView {
      if model.token == nil {
        TextField("Kód", text: $code)
        Button("Spárovat") { Task { await model.pair(code) } }
      } else {
        Button("Jsem tu") { Task { await model.checkIn(placeId: placeId) } }
      }
      Text(model.log).font(.footnote)
    }
  }
}
