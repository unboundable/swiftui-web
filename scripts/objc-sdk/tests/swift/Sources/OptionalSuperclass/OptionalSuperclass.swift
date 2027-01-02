// Don't repair these two lines: check.sh needs an error for each. A class can have no superclass, so Swift must ask for an unwrapping, and a
// test that runs cannot tell AnyClass? from AnyClass!.
import ObjectiveC

let parentOfObject: AnyClass = NSObject().superclass
let parentOfClass: AnyClass = NSObject.superclass()
