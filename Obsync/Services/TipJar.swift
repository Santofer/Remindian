#if APPSTORE
import StoreKit

/// Optional tip jar (consumable in-app purchases). A tip unlocks nothing, gates
/// nothing and stores nothing: the transaction is finished and forgotten.
@MainActor
final class TipJar: ObservableObject {
    static let productIDs = [
        "com.remindian.app.tip.small",
        "com.remindian.app.tip.medium",
        "com.remindian.app.tip.large",
    ]

    enum State: Equatable {
        case idle, loading, purchasing, thanked
        case failed(String)
    }

    @Published var products: [Product] = []
    @Published var state: State = .idle
    /// True once the store has answered (with or without products).
    @Published var loaded = false

    private var updatesTask: Task<Void, Never>?

    init() {
        // Finishes purchases that were interrupted (app quit, Ask to Buy, ...).
        updatesTask = Task.detached {
            for await result in Transaction.updates {
                if case .verified(let transaction) = result {
                    await transaction.finish()
                }
            }
        }
    }

    deinit { updatesTask?.cancel() }

    func load() async {
        state = .loading
        do {
            products = try await Product.products(for: Self.productIDs).sorted { $0.price < $1.price }
        } catch {
            products = []  // the UI shows nothing when the store is unreachable
        }
        state = .idle
        loaded = true
    }

    func buy(_ product: Product) async {
        state = .purchasing
        do {
            switch try await product.purchase() {
            case .success(let verification):
                switch verification {
                case .verified(let transaction):
                    await transaction.finish()
                    state = .thanked
                case .unverified(_, let error):
                    state = .failed(error.localizedDescription)
                }
            case .userCancelled:
                state = .idle
            case .pending:
                state = .idle  // Ask to Buy: Transaction.updates delivers it later
            @unknown default:
                state = .idle
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}
#endif
