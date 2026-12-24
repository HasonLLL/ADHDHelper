#import "History.h"
#include <sys/file.h>
#include <unistd.h>

static NSString *const historyName=@"history.json";
static NSString *const prefix=@"progress-";

static id readJSON(NSString *path) {
    NSData *data=[NSData dataWithContentsOfFile:path];
    return data?[NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:NULL]:nil;
}
static BOOL writeJSON(id value,NSString *path) {
    NSData *data=[NSJSONSerialization dataWithJSONObject:value options:0 error:NULL];
    return data && [data writeToFile:path options:NSDataWritingAtomic error:NULL];
}

@implementation QFHistory {
    NSString *folder;
    NSMutableSet<NSString *> *retired;
    BOOL unreadable,invalidProgress,writeFailed;
    int lock;
}
+(NSArray *)readCompleted:(NSString *)directory {
    NSString *path=[directory stringByAppendingPathComponent:historyName];
    if(![NSFileManager.defaultManager fileExistsAtPath:path])return @[];
    id rows=readJSON(path);
    if(![rows isKindOfClass:NSArray.class])return nil;
    for(id row in rows) {
        if(![row isKindOfClass:NSDictionary.class] ||
           ![row[@"events"] isKindOfClass:NSArray.class] ||
           (row[@"trial"] && ![row[@"trial"] isKindOfClass:NSDictionary.class]))return nil;
    }
    return rows;
}
-(NSString *)path:(NSString *)key {
    return [folder stringByAppendingPathComponent:
            [NSString stringWithFormat:@"%@%@.json",prefix,key]];
}
-(instancetype)initWithDirectory:(NSString *)directory {
    if(!(self=[super init]))return nil;
    lock=-1;
    folder=[directory copy];
    NSFileManager *fm=NSFileManager.defaultManager;
    if(![fm createDirectoryAtPath:folder withIntermediateDirectories:YES
        attributes:@{NSFilePosixPermissions:@0700} error:NULL])return nil;
    // A second app copy must never recover the live copy's in-progress rounds.
    lock=open(folder.fileSystemRepresentation,O_RDONLY|O_DIRECTORY|O_CLOEXEC);
    if(lock<0 || flock(lock,LOCK_EX|LOCK_NB)!=0)return nil;
    retired=[NSMutableSet new];
    _rows=[[QFHistory readCompleted:folder] mutableCopy];
    if(!_rows){unreadable=YES;_rows=[NSMutableArray new];}
    NSMutableSet *seen=[NSMutableSet new];
    for(NSDictionary *row in _rows)if(row[@"id"])[seen addObject:row[@"id"]];
    NSMutableArray *recovered=[NSMutableArray new];
    NSArray *names=[fm contentsOfDirectoryAtPath:folder error:NULL];
    if(!names)unreadable=YES;
    for(NSString *name in names) {
        if(![name hasPrefix:prefix] || ![name hasSuffix:@".json"])continue;
        NSString *key=[name.stringByDeletingPathExtension substringFromIndex:prefix.length];
        if(![[NSUUID alloc] initWithUUIDString:key])continue;
        if(![seen containsObject:key]){
            NSMutableDictionary *row=readJSON([self path:key]);
            if(![row isKindOfClass:NSDictionary.class] || ![row[@"id"] isEqual:key] ||
               ![row[@"events"] isKindOfClass:NSArray.class] ||
               (row[@"trial"] && ![row[@"trial"] isKindOfClass:NSDictionary.class])){
                invalidProgress=YES;continue;
            }
            [recovered addObject:row];
        }
        // The archive may have been committed just before an unexpected exit.
        [retired addObject:key];
    }
    [recovered sortUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"endedAt" ascending:NO]]];
    [_rows insertObjects:recovered atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(0,recovered.count)]];
    if(retired.count)[self save];
    return self;
}
-(void)dealloc {if(lock>=0)close(lock);}
-(BOOL)needsAttention {return unreadable||invalidProgress||writeFailed;}
-(BOOL)checkpoint:(NSDictionary *)row {
    return writeJSON(row,[self path:row[@"id"]]);
}
-(BOOL)finish:(NSMutableDictionary *)row {
    [_rows insertObject:row atIndex:0];
    [retired addObject:row[@"id"]];
    // Keep the final seconds even if the larger history write fails.
    [self checkpoint:row];
    return [self save];
}
-(BOOL)save {
    // Do not overwrite an unreadable archive with an empty or partial list.
    writeFailed=unreadable || !writeJSON(_rows,[folder stringByAppendingPathComponent:historyName]);
    if(writeFailed)return NO;
    NSFileManager *fm=NSFileManager.defaultManager;
    for(NSString *key in retired.allObjects){
        NSString *path=[self path:key];
        if(![fm fileExistsAtPath:path] || [fm removeItemAtPath:path error:NULL])[retired removeObject:key];
        else writeFailed=YES;
    }
    return !writeFailed;
}
@end
