import Foundation
struct CatStub { let name: String }
enum Cats { static func get(_ id: String) -> CatStub { CatStub(name: id) } }
extension Date { var startOfDay: Date { Calendar.current.startOfDay(for: self) } }
extension Date {
    func addingMonths(_ n: Int) -> Date { Calendar.current.date(byAdding: .month, value: n, to: self) ?? self }
}
