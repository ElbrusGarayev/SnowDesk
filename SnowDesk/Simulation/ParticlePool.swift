/// Fixed-capacity, contiguous storage with O(1) add and swap-remove. Never allocates after init.
final class ParticlePool<Element> {
    let capacity: Int
    let items: UnsafeMutablePointer<Element>
    private(set) var count = 0

    init(capacity: Int, placeholder: Element) {
        self.capacity = capacity
        items = .allocate(capacity: capacity)
        items.initialize(repeating: placeholder, count: capacity)
    }

    deinit {
        items.deinitialize(count: capacity)
        items.deallocate()
    }

    var free: Int { capacity - count }

    @discardableResult @inline(__always)
    func add(_ e: Element) -> Bool {
        guard count < capacity else { return false }
        items[count] = e
        count += 1
        return true
    }

    @inline(__always)
    func remove(at i: Int) {
        count -= 1
        if i != count { items[i] = items[count] }
    }

    func removeAll() { count = 0 }
}
