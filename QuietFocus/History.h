#import <Foundation/Foundation.h>

// The caller supplies only the same redacted fields that appear in a review.
@interface QFHistory : NSObject
@property(nonatomic,readonly) NSMutableArray<NSMutableDictionary *> *rows;
@property(nonatomic,readonly) BOOL needsAttention;
-(instancetype)initWithDirectory:(NSString *)directory;
-(BOOL)checkpoint:(NSDictionary *)row;
-(BOOL)finish:(NSMutableDictionary *)row;
-(BOOL)save;
+(NSArray *)readCompleted:(NSString *)directory;
@end
