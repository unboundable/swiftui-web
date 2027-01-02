// Don't repair these lines: check.sh needs the text beside each of them from Swift. All three results can be nil, and a test that runs cannot
// tell AnyClass? from AnyClass!.
import ObjectiveC

let parentOfObject: AnyClass = NSObject().superclass // must be unwrapped
let parentOfClass: AnyClass = NSObject.superclass() // must be unwrapped
let target: Any = NSObject().forwardingTarget(for: #selector(NSObject.copy)) // implicitly coerced from 'Any?' to 'Any'
