import Foundation
struct CatStub { let name: String }
enum Cats { static func get(_ id: String) -> CatStub { CatStub(name: id) } }
extension Date { var startOfDay: Date { Calendar.current.startOfDay(for: self) } }
