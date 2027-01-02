// Swift on the threads SDK. Two pthreads, released together for each phase:
// 1. ask libobjc for Updated, which Swift lists for libobjc to realize through a Swift metadata initializer (its
//    field's size comes from a library-evolution module), so both reach class_realize's call of that initializer,
//    which runs without libobjc's lock;
// 2. ask for the name of a generic class, which libobjc gets from Swift's lazy class namer, also without its lock;
// 3. first use Derived, a subclass of a generic NSObject subclass, and send it an @objc method, which races +initialize
//    and the method caches (Swift's metadata cache realizes Derived once, on one thread);
// 4. each add 1 to one counter 1000000 times under objc_sync_enter.
// The results are exact only if the threads stdlib, libobjc's locks and the shared memory work together. Then the main
// thread calls Guarded.h's static inline @try function, which Swift compiles into its own object, with a function that
// throws; it returns 1 only if swift-frontend keeps that handler. GuardedMessage does the same around a message that the
// object does not recognize. Next it calls LinkTimeGuarded's @try function, which
// wasm-ld compiles from bitcode; it returns 1 only if the toolset gives wasm-ld the exception options. Then it lets
// Objective-C call a method of Derived by its type, for which swift-frontend writes the code, and sends a message that no
// class has to an object that forwards it. A BOOL goes to and from Objective-C, where it is a bool. The members of NSObject have
// the optional types that they have with Apple's SDK. Last, Objective-C holds a weak reference to a Swift object that goes. Each
// phase prints its name first, so a hang or a trap names the phase that stopped.
import Guarded
import LinkTimeGuarded
import ObjectiveC
import Opaque
import WASILibc
import wasi_pthread

class Base<T>: NSObject {}

final class Derived: Base<Int> {
    @objc dynamic func one() -> Int { 1 }
    @objc dynamic var level: Float = 0
    @objc dynamic func isReady() -> Bool { true }
    @objc(mix:and:with:) dynamic func mix(_ a: Double, _ b: Int64, _ c: Float) -> Double { a + Double(b) + Double(c) }
}

final class Plain {}

@objc(ThreadsSmokeUpdated) final class Updated: NSObject {
    var field = Opaque()
    @objc dynamic func one() -> Int { field.value }
}

let threadCount = 2
let sends = 100_000
let increments = 1_000_000

// Shared state lives behind pointers: Swift's exclusivity checks would trap on two threads modifying one global.
let gateLock = UnsafeMutablePointer<pthread_mutex_t>.allocate(capacity: 1)
let gateOpened = UnsafeMutablePointer<pthread_cond_t>.allocate(capacity: 1)
let arrivals = UnsafeMutablePointer<Int>.allocate(capacity: 1)
let sums = UnsafeMutablePointer<Int>.allocate(capacity: threadCount)
let names = UnsafeMutablePointer<String>.allocate(capacity: threadCount)
let counter = UnsafeMutablePointer<Int>.allocate(capacity: 1)
// Don't drop this type: with a header that says nothing of nullability, and without the API notes of the SDK, a new object is optional.
let lock: NSObject = NSObject()
pthread_mutex_init(gateLock, nil)
pthread_cond_init(gateOpened, nil)
arrivals.initialize(to: 0)
sums.initialize(repeating: 0, count: threadCount)
names.initialize(repeating: "", count: threadCount)
counter.initialize(to: 0)

/// Returns once every thread has called it `round` times, so the threads start each phase together.
func gate(_ round: Int) {
    pthread_mutex_lock(gateLock)
    arrivals.pointee += 1
    if arrivals.pointee == round * threadCount {
        pthread_cond_broadcast(gateOpened)
    }
    while arrivals.pointee < round * threadCount {
        pthread_cond_wait(gateOpened, gateLock)
    }
    pthread_mutex_unlock(gateLock)
}

/// Starts phase `round` on both threads; thread 0 names it once the gate opens, before either can stall in it.
func phase(_ index: Int, _ round: Int, _ name: String) {
    gate(round)
    if index == 0 {
        print("phase: \(name)")
    }
}

func work(_ index: Int) {
    phase(index, 1, "libobjc realizes Updated through its Swift metadata initializer")
    guard let updated = objc_lookUpClass("ThreadsSmokeUpdated") else {
        fatalError("libobjc has no class ThreadsSmokeUpdated")
    }
    precondition(class_getInstanceMethod(updated, #selector(Updated.one)) != nil, "Updated has no method one")

    phase(index, 2, "the lazy name of a generic class")
    names[index] = String(cString: class_getName(Base<Int>.self))

    phase(index, 3, "first use of Derived and its @objc sends")
    let object = Derived()
    var sum = 0
    for _ in 0..<sends {
        sum += object.one()
    }
    sums[index] = sum

    phase(index, 4, "objc_sync count")
    for _ in 0..<increments {
        objc_sync_enter(lock)
        counter.pointee += 1
        objc_sync_exit(lock)
    }
}

setvbuf(stdout, nil, _IONBF, 0)
print("phase: threads start")
var threads = [pthread_t?](repeating: nil, count: threadCount)
for index in 0..<threadCount {
    let result = pthread_create(&threads[index], nil, { context in
        work(Int(bitPattern: context) - 1)
        return nil
    }, UnsafeMutableRawPointer(bitPattern: index + 1))
    precondition(result == 0, "pthread_create failed with \(result)")
}
for thread in threads {
    pthread_join(thread!, nil)
}

print("phase: a header's @catch in Swift's object")
let caught = GuardedCatch(GuardedThrow)
print("phase: a header's @catch around a message")
let caughtMessage = GuardedMessage()
print("phase: a @catch that wasm-ld compiles at link time")
let linkTimeCaught = LinkTimeCatch()
print("phase: a call to a Swift method by its type")
let target = Derived()
let mixed = MixByType(target)
let levelSet = SetLevelByType(target)
print("phase: a message from Swift to an object that forwards it")
ForwardByType()
let forwarded = GuardedObject().forwarded(with: 0.5, and: 20, and: 0.25)
print("phase: a BOOL between Swift and Objective-C")
var only: ObjCBool = true
let hasFlag = GuardedObject().has(0x100, in: 0x300, only: &only) && !only.boolValue
let hasNone = !GuardedObject().has(0x400, in: 0, only: &only) && only.boolValue
let yes = [ReadyAsInt(target), Int32(GuardedObject().number(true)), Int32(GuardedObject().number(false))]
let readyType = String(cString: method_getTypeEncoding(class_getInstanceMethod(Derived.self, #selector(Derived.isReady))!)!)
print("phase: the optional types of NSObject")
// Don't call these methods in place of naming them: a call unwraps a result of type T! without a word. Clang does not report a note with a
// wrong selector either.
let anyObject = NSObject()
let types: [(Any.Type, Any.Type)] = [
    (type(of: { NSObject() }), (() -> NSObject).self),
    (type(of: anyObject.copy), (() -> Any).self),
    (type(of: anyObject.mutableCopy), (() -> Any).self),
    (type(of: anyObject.`self`), (() -> NSObject).self),
    (type(of: anyObject.isEqual), ((Any?) -> Bool).self),
    (type(of: anyObject.isKind), ((AnyClass) -> Bool).self),
    (type(of: anyObject.isMember), ((AnyClass) -> Bool).self),
    (type(of: anyObject.conforms(to:)), ((Protocol) -> Bool).self),
    (type(of: NSObject.isSubclass(of:)), ((AnyClass) -> Bool).self),
    (type(of: anyObject.perform(_:)), ((Selector?) -> Unmanaged<AnyObject>?).self),
    (type(of: anyObject.perform(_:with:)), ((Selector?, Any?) -> Unmanaged<AnyObject>?).self),
    (type(of: anyObject.perform(_:with:with:)), ((Selector?, Any?, Any?) -> Unmanaged<AnyObject>?).self),
    (type(of: anyObject.forwardingTarget(for:)), ((Selector?) -> Any?).self),
    (type(of: { anyObject.superclass }), (() -> AnyClass?).self),
    (type(of: { NSObject.superclass() }), (() -> AnyClass?).self),
]
let otherTypes = types.filter { $0 != $1 }.map { "\($0) in place of \($1)" }
print("phase: a weak reference to a Swift object that goes")
var plain: Plain? = Plain()
WatchWeakly(plain!)
let aliveBefore = withExtendedLifetime(plain) { WatchedIsAlive() }
plain = nil
let aliveAfter = WatchedIsAlive()

let sendsMatch = (0..<threadCount).allSatisfy { sums[$0] == sends }
let namesMatch = names[0].hasPrefix("_Tt") && names[0] == names[1]
print("Updated realized on both threads; Base<Int> named \(names[0]) and \(names[1]); " +
      "Derived.one() summed to \((0..<threadCount).map { sums[$0] }) of \(sends) each; counted \(counter.pointee); " +
      "the header's @catch returned \(caught) and \(caughtMessage); the link-time @catch returned \(linkTimeCaught); " +
      "the call by type returned \(mixed), and the setter \(levelSet) with the level \(target.level); " +
      "the forwarded message returned \(forwarded); the flags were \(hasFlag) and \(hasNone), YES and NO as numbers \(yes), and the type of isReady \(readyType); the wrong types were \(otherTypes); the weak reference was \(aliveBefore) and then \(aliveAfter)")
exit(sendsMatch && namesMatch && counter.pointee == threadCount * increments && caught == 1 && caughtMessage == 1 && linkTimeCaught == 1 &&
     mixed == 20.75 && levelSet == 1 && target.level == 0.5 && forwarded == 20.75 && hasFlag && hasNone && yes == [1, 1, 0] && readyType.hasPrefix("B") &&
     otherTypes.isEmpty && aliveBefore == 1 && aliveAfter == 0 ? 0 : 1)
