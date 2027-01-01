// on WebAssembly a cast of objc_msgSendSuper needs the definition of struct Rect; that of a template counts from its first use, as in sizeof
#include <objc/message.h>

struct Rect;
typedef struct Rect (*GetRect)(struct objc_super *, SEL);
GetRect getter(void);
GetRect getter(void) { return (GetRect)objc_msgSendSuper; }
