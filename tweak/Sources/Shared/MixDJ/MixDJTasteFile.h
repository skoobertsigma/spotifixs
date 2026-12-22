// Foundation-only archive format. The caller holds the Files security scope throughout each operation.
#import <Foundation/Foundation.h>

NSString *SGMixDJTasteFileName(NSUUID *identity);
BOOL SGMixDJTasteFileWrite(NSURL *folder, NSUUID *identity, NSDictionary *memory, BOOL create, BOOL (^current)(void));
NSDictionary *SGMixDJTasteFileRead(NSURL *file);
