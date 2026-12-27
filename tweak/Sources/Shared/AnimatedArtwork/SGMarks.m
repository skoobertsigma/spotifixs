#import "SGMarks.h"
#import "SGArtistMusicKit.h"
#import "SGFanart.h"
#import "Core/SGDataRoot.h"
#import "Core/SGPrefs.h"
#import "Core/SGLocalize.h"
#import <sys/stat.h>
#import <unistd.h>

static NSString *identifier(NSString *uri) {
    if (uri.length != 37 || ![uri hasPrefix:@"spotify:artist:"]) return nil;
    NSString *value = [uri substringFromIndex:15];
    return [value rangeOfString:@"[^A-Za-z0-9]" options:NSRegularExpressionSearch].length ? nil : value;
}

static NSURL *directory(BOOL local) {
    NSURL *base = SGDataRoot(local ? NSApplicationSupportDirectory : NSCachesDirectory);
    NSURL *dir = [base URLByAppendingPathComponent:SGMarkLibraryName isDirectory:YES];
    if (!dir || ![NSFileManager.defaultManager createDirectoryAtURL:dir withIntermediateDirectories:YES
        attributes:@{NSFilePosixPermissions:@0700} error:nil]) return nil;
    struct stat st;
    if (lstat(dir.fileSystemRepresentation,&st) || !S_ISDIR(st.st_mode)) return nil;
    if (local) {
        NSNumber *excluded = nil;
        if (![dir getResourceValue:&excluded forKey:NSURLIsExcludedFromBackupKey error:nil] || !excluded.boolValue)
            if (![dir setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil]) return nil;
    }
    return dir;
}
static NSURL *pathFor(NSString *uri, NSString *kind, BOOL local) {
    NSString *artist = identifier(uri);
    return artist ? [directory(local) URLByAppendingPathComponent:[artist stringByAppendingPathExtension:kind]] : nil;
}
static NSDictionary *readRecord(NSURL *url) {
    if (!url) return nil;
    NSData *data = [NSData dataWithContentsOfURL:url options:NSDataReadingMappedIfSafe error:nil];
    id obj = data ? [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:nil error:nil] : nil;
    return [obj isKindOfClass:NSDictionary.class] ? obj : nil;
}
static BOOL saveRecord(NSURL *url, NSDictionary *obj) {
    if (!url) return NO;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:obj format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
    return [data writeToURL:url options:NSDataWritingAtomic | NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil];
}
static NSDictionary *packed(NSDictionary *row) {
    NSMutableDictionary *copy = row.mutableCopy;
    UIImage *image = copy[@"image"];
    if (image) copy[@"png"] = UIImagePNGRepresentation(image);
    [copy removeObjectForKey:@"image"];
    return copy;
}
static NSDictionary *unpacked(NSDictionary *row) {
    NSMutableDictionary *copy = row.mutableCopy;
    if (copy[@"png"]) copy[@"image"] = [UIImage imageWithData:copy[@"png"]];
    [copy removeObjectForKey:@"png"];
    return copy;
}

NSDictionary *SGMarkChoice(NSString *uri, NSString *revision) {
    NSDictionary *row = readRecord(pathFor(uri, @"choice", YES));
    if (![row[@"revision"] isEqual:revision ?: @""]) return nil;
    return unpacked(row);
}
BOOL SGMarkPin(NSString *uri, NSString *revision, NSDictionary *row) {
    NSURL *file = pathFor(uri, @"choice", YES);
    if (!file) return NO;
    if (!row) return unlink(file.fileSystemRepresentation) == 0 || errno == ENOENT;
    NSMutableDictionary *copy = [packed(row) mutableCopy];
    copy[@"revision"] = revision ?: @"";
    if (row[@"image"] && !copy[@"png"]) return NO;
    if ([row[@"provider"] isEqual:@"apple"]) [copy removeObjectForKey:@"png"];
    return saveRecord(file, copy);
}
NSArray *SGMarkLocal(NSString *uri) {
    NSMutableArray *rows = [NSMutableArray array];
    for (NSDictionary *obj in readRecord(pathFor(uri, @"library", YES))[@"items"]) {
        NSDictionary *row = unpacked(obj);
        if (row[@"image"]) [rows addObject:row];
    }
    return rows;
}
BOOL SGMarkUpdateLocal(NSString *uri, NSDictionary *row, BOOL remove) {
    if (!row[@"id"] || !row[@"image"]) return NO;
    NSURL *url = pathFor(uri, @"library", YES);
    NSMutableArray *rows = [readRecord(url)[@"items"] mutableCopy] ?: [NSMutableArray array];
    NSUInteger index = [rows indexOfObjectPassingTest:^BOOL(NSDictionary *item, NSUInteger i, BOOL *stop) {
        return [item[@"id"] isEqual:row[@"id"]];
    }];
    if (index != NSNotFound) [rows removeObjectAtIndex:index];
    if (!remove) {
        NSDictionary *obj = packed(row);
        if (!obj[@"png"] || rows.count >= 24) return NO;
        [rows addObject:obj];
    }
    if (!url) return NO;
    if (rows.count) {
        if (!saveRecord(url, @{@"items":rows})) return NO;
    } else if (unlink(url.fileSystemRepresentation) && errno != ENOENT) return NO;
    NSDictionary *pin = readRecord(pathFor(uri, @"choice", YES));
    if ((remove || [row[@"reported"] boolValue] || ![row[@"approved"] boolValue]) && [pin[@"id"] isEqual:row[@"id"]])
        return SGMarkPin(uri, pin[@"revision"], nil);
    return YES;
}

NSArray<NSString *> *SGMarkOrder(void) {
    NSArray *defaults = @[@"fanart", @"apple", @"audio", @"commons", @"community", @"signature", @"extract"];
    NSMutableOrderedSet *order = [NSMutableOrderedSet orderedSet];
    for (NSString *key in [NSUserDefaults.standardUserDefaults arrayForKey:SGMarkPriority])
        if ([defaults containsObject:key]) [order addObject:key];
    [order addObjectsFromArray:defaults];
    return order.array;
}
NSString *SGMarkLabel(NSString *provider) {
    if ([provider isEqual:@"signature"]) return SGL(@"marks.signature", @"Wikimedia signature");
    if ([provider isEqual:@"community"]) return SGL(@"marks.local", @"Community artwork · On this device");
    if ([provider isEqual:@"extract"]) return SGL(@"marks.extract", @"Reviewed autograph");
    if ([provider isEqual:@"custom"]) return SGL(@"marks.personal", @"Custom logo");
    if ([provider isEqual:@"name"]) return SGL(@"marks.name", @"Artist name");
    return @{@"fanart":@"Fanart.tv", @"apple":@"Apple Music", @"audio":@"TheAudioDB",
             @"commons":@"Wikimedia Commons", @"bundle":@"Spotifix"}[provider ?: @""] ?: @"";
}
static BOOL enabled(NSString *key) {
    if ([key isEqual:@"signature"] || [key isEqual:@"extract"]) return SGEnabled(SGMarkSignatures);
    if ([key isEqual:@"community"]) return SGEnabled(SGMarkCommunity);
    if ([key isEqual:@"fanart"]) return SGEnabled(SGKeyFanartLogos) && (SGFanartProjectKey().length || SGFanartKey().length);
    if ([key isEqual:@"apple"]) return SGEnabled(SGMarkAppleEnabled) && ([SGArtistKit() authorized] || SGMarkHasAppleToken());
    return YES;
}
SGArtistLogoAdjustments SGMarkStyle(NSDictionary *row) {
    NSString *provider = row[@"provider"];
    BOOL signature = [provider isEqual:@"signature"] || [provider isEqual:@"extract"];
    NSInteger color = [row[@"color"] ?: @(SGInt(SGMarkColor, 0)) integerValue];
    CGFloat size = [row[@"size"] ?: @(SGInt(SGMarkSize, 100)) doubleValue] / 100.;
    CGFloat offset = [row[@"offset"] doubleValue];
    SGArtistLogoTint tint = color == 2 ? SGArtistLogoTintWhite : color == 1 ? SGArtistLogoTintOriginal : SGArtistLogoTintAutomatic;
    if ([provider isEqual:@"audio"]) tint = SGArtistLogoTintOriginal;
    return (SGArtistLogoAdjustments){YES, MIN(1.4, MAX(.5, size)) * (signature ? 1.08 : 1), MIN(24,MAX(-24,offset)), tint, NO, YES};
}

// Settings can change on the main queue while cached or network results
// are waiting there. Publish cancellation before notifying the headers.
static _Atomic(NSUInteger) epoch;
NSUInteger SGMarkGeneration(void) { return epoch; }
void SGMarkSourcesChanged(void) {
    epoch++;
    SGMarkNotify(nil);
}
static NSMutableDictionary *jobs;
static NSCache *volatileCache;
static NSTimeInterval refreshAfter;
static NSTimeInterval now(void) { return NSDate.date.timeIntervalSince1970; }
void SGMarkNotify(NSString *uri) {
    dispatch_async(dispatch_get_main_queue(), ^{
        [NSNotificationCenter.defaultCenter postNotificationName:SGMarkChanged object:uri];
    });
}
void SGMarkRefresh(NSString *uri, BOOL clear) {
    dispatch_async(SGMarkQueue(), ^{
        epoch++;
        if (clear) {
            NSURL *dir = directory(NO);
            if (dir) [NSFileManager.defaultManager removeItemAtURL:dir error:nil];
            [volatileCache removeAllObjects];
        }
        refreshAfter = now();
        [NSUserDefaults.standardUserDefaults setDouble:refreshAfter forKey:@"spotifyglass.artistMarks.refreshed"];
        SGMarkNotify(uri);
    });
}

// The system may purge Caches at any point. Trim the oldest files as well,
// without scanning the directory on every artist visit.
static void prune(void) {
    static NSTimeInterval last;
    if (now() - last < 1800) return;
    last = now();
    NSURL *dir = directory(NO);
    if (!dir) return;
    NSArray *keys = @[NSURLContentModificationDateKey, NSURLFileSizeKey];
    NSArray *files = [NSFileManager.defaultManager contentsOfDirectoryAtURL:dir includingPropertiesForKeys:keys options:0 error:nil];
    NSMutableArray *records = [NSMutableArray array];
    unsigned long long bytes = 0;
    for (NSURL *file in files) {
        NSDictionary *attrs = [file resourceValuesForKeys:keys error:nil];
        if (!attrs[NSURLContentModificationDateKey]) continue;
        bytes += [attrs[NSURLFileSizeKey] unsignedLongLongValue];
        [records addObject:@[file, attrs[NSURLContentModificationDateKey], attrs[NSURLFileSizeKey] ?: @0]];
    }
    if (bytes <= 128*1024*1024) return;
    [records sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b){ return [a[1] compare:b[1]]; }];
    for (NSArray *record in records) {
        if (bytes <= 96*1024*1024) break;
        if ([NSFileManager.defaultManager removeItemAtURL:record[0] error:nil]) bytes -= [record[2] unsignedLongLongValue];
    }
}

static NSDictionary *cached(NSString *uri, NSString *kind) {
    return [kind isEqual:@"apple"] ? [volatileCache objectForKey:uri] : readRecord(pathFor(uri, kind, NO));
}
NSArray *SGMarkPhotoReferences(NSString *uri) {
    return cached(uri,@"signedPhotos")[@"value"] ?: @[];
}

static BOOL fresh(NSDictionary *entry) {
    return [entry[@"date"] doubleValue] >= refreshAfter && [entry[@"expiry"] doubleValue] > now();
}
static void cache(NSString *uri, NSString *kind, id value, BOOL ok, NSUInteger generation, BOOL expanded) {
    if (generation != epoch) return;
    BOOL mapping = [kind isEqual:@"brainz"] || [kind isEqual:@"wikidata"];
    NSDictionary *old = cached(uri,kind);
    if (!ok && ![value count] && [old[@"value"] count]) value = old[@"value"];
    NSTimeInterval duration = !ok ? 120 : ![value count] ? 12*3600 : (mapping ? 14 : 7)*86400;
    NSDictionary *entry = @{@"value":value, @"date":@(now()), @"expiry":@(now()+duration), @"ok":@(ok), @"expanded":@(expanded)};
    if ([kind isEqual:@"apple"]) [volatileCache setObject:entry forKey:uri];
    else saveRecord(pathFor(uri,kind,NO), entry);
}
static NSArray *decodeRows(NSArray *rows) {
    NSMutableArray *decoded = [NSMutableArray array];
    for (NSDictionary *record in rows) {
        NSDictionary *row = unpacked(record);
        if (row[@"image"]) [decoded addObject:row];
    }
    return decoded;
}

@interface SGMarkSearch : NSObject
@property (nonatomic, copy) NSString *uri, *name;
@property (nonatomic, strong) NSMutableDictionary *identity;
@property (nonatomic, strong) NSArray *order, *local;
@property (nonatomic, strong) NSMutableArray *answers, *listeners;
@property (nonatomic) NSUInteger generation;
@property (nonatomic) BOOL all, refresh, partial, resolved, identityIncomplete;
- (void)step:(NSUInteger)index;
@end

@implementation SGMarkSearch
- (void)emit:(NSArray *)rows final:(BOOL)final {
    NSArray *listeners = _listeners.copy;
    if (final) [jobs removeObjectForKey:@[_uri,_name,@(_all),@(_refresh),@(_generation)]];
    BOOL definitive = final && !_partial;
    NSUInteger generation = _generation;
    dispatch_async(dispatch_get_main_queue(), ^{
        for (SGMarkReply listener in listeners) {
            if (generation == epoch) listener(rows, definitive);
            else if (final) listener(@[], NO);
        }
    });
}
- (NSArray *)localRows:(NSString *)key {
    NSMutableArray *list = [NSMutableArray array];
    for (NSDictionary *row in _local)
        if ([row[@"provider"] isEqual:key] && [row[@"approved"] boolValue] && ![row[@"reported"] boolValue]) [list addObject:row];
    [list sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b){ return [b[@"vote"] compare:a[@"vote"]]; }];
    if ([key isEqual:@"community"]) {
        NSURL *file = [SGResourceBundle() URLForResource:identifier(_uri) withExtension:@"png" subdirectory:@"ArtistMarks"];
        UIImage *image = file ? SGMarkDecode([NSData dataWithContentsOfURL:file], NO, NULL) : nil;
        if (image) [list addObject:@{@"provider":@"bundle", @"image":image}];
    }
    return list;
}
- (void)resolve:(NSUInteger)i then:(dispatch_block_t)done {
    if (i == 2 || _generation != epoch) { _resolved = YES; done(); return; }
    NSString *key = i ? @"wikidata" : @"brainz";
    NSDictionary *entry = cached(_uri,key);
    BOOL reuse = !_refresh && fresh(entry);
    SGMarkIdentityReply use = ^(NSDictionary *fields, BOOL ok) {
        if (!reuse) cache(self.uri,key,fields ?: @{},ok,self.generation,NO);
        if (!ok) self.identityIncomplete = YES;
        if (!ok && !fields.count) fields = entry[@"value"];
        BOOL conflict = NO;
        for (NSString *k in @[@"mbid",@"qid",@"appleID"])
            if (fields[k] && self.identity[k] && ![fields[k] isEqual:self.identity[k]]) conflict = YES;
        if (!conflict && fields.count) [self.identity addEntriesFromDictionary:fields];
        [self resolve:i+1 then:done];
    };
    if (reuse) use(entry[@"value"], [entry[@"ok"] boolValue]);
    else if (i) SGMarkWikidata(_identity.copy, use);
    else SGMarkBrainz(identifier(_uri), _name, use);
}
- (void)download:(NSArray *)assets position:(NSUInteger)i key:(NSString *)key rows:(NSMutableArray *)rows
        definitive:(BOOL)ok done:(SGMarkReply)done {
    if (_generation != epoch || !SGEnabled(SGMarkLogos) || !enabled(key)) { done(@[], NO); return; }
    if (i >= MIN(assets.count, 6) || rows.count >= (_all ? 5 : [key isEqual:@"fanart"] ? 2 : 1)) {
        [rows sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b){ return [b[@"score"] compare:a[@"score"]]; }];
        done(rows, ok);
        return;
    }
    NSDictionary *asset = assets[i];
    SGMarkGET([NSURL URLWithString:asset[@"url"]], nil, ^(NSData *bytes, NSInteger code) {
        CGFloat quality = 0;
        UIImage *image = SGMarkDecode(bytes, NO, &quality);
        if (image) {
            NSMutableDictionary *row = asset.mutableCopy;
            row[@"provider"] = key;
            row[@"image"] = image;
            row[@"score"] = @([row[@"score"] doubleValue] + quality);
            [rows addObject:row];
        }
        BOOL valid = image || code == 404 || code == 410 || code == 200;
        [self download:assets position:i+1 key:key rows:rows definitive:ok && valid done:done];
    });
}
- (void)step:(NSUInteger)i {
    if (_generation != epoch || !SGEnabled(SGMarkLogos)) { _partial = YES; [self emit:@[] final:YES]; return; }
    if (i >= _order.count || (!_all && _answers.count)) { [self emit:_answers.copy final:YES]; return; }
    NSString *key = _order[i];
    if (!enabled(key)) { [self step:i+1]; return; }
    if ([key isEqual:@"community"] || [key isEqual:@"extract"]) {
        NSArray *local = [self localRows:key];
        [_answers addObjectsFromArray:local];
        if ([key isEqual:@"extract"] && !local.count && (_all || SGEnabled(SGMarkBackground)) &&
            (_refresh || !fresh(cached(_uri,@"signedPhotos")))) {
            // Never add a source photograph to answers, even when no mark
            // was found. Review is a separate operation in the gallery.
            if (!_resolved) { [self resolve:0 then:^{ [self step:i]; }]; return; }
            SGMarkSignedPhotos(_identity.copy, ^(NSArray *refs, BOOL ok) {
                cache(self.uri,@"signedPhotos",refs,ok && !self.identityIncomplete,self.generation,YES);
                [self step:i+1];
            });
            return;
        }
        [self step:i+1]; return;
    }
    NSDictionary *entry = cached(_uri, key);
    NSArray *stored = decodeRows(entry[@"value"]);
    if (!_refresh && fresh(entry) && (!_all || !stored.count || [entry[@"expanded"] boolValue])) {
        [_answers addObjectsFromArray:stored];
        if (![entry[@"ok"] boolValue]) _partial = YES;
        [self step:i+1]; return;
    }
    if (!_resolved) { [self resolve:0 then:^{ [self step:i]; }]; return; }
    SGMarkReply providerReply = ^(NSArray *assets, BOOL ok) {
        [self download:assets position:0 key:key rows:[NSMutableArray array] definitive:ok done:^(NSArray *rows, BOOL complete) {
            BOOL reliable = complete && (rows.count || !self.identityIncomplete);
            NSMutableArray *encoded = [NSMutableArray array];
            for (NSDictionary *row in rows) [encoded addObject:packed(row)];
            cache(self.uri,key,encoded,reliable,self.generation,self.all);
            if (!reliable) self.partial = YES;
            [self.answers addObjectsFromArray:!reliable && !rows.count ? stored : rows];
            [self step:i+1];
        }];
    };
    if (_generation != epoch || !enabled(key)) { [self step:i+1]; return; }
    if ([key isEqual:@"fanart"]) SGMarkFanart(_identity.copy, providerReply);
    else if ([key isEqual:@"apple"]) SGMarkApple(_identity.copy, providerReply);
    else if ([key isEqual:@"audio"]) SGMarkAudioDB(_identity.copy, providerReply);
    else SGMarkCommons(_identity.copy, [key isEqual:@"signature"], providerReply);
}
- (void)start {
    _identity = [@{@"spotifyID":identifier(_uri), @"name":_name} mutableCopy];
    _answers = [NSMutableArray array];
    _local = SGMarkLocal(_uri);
    NSMutableArray *order = [NSMutableArray array];
    for (NSString *key in SGMarkOrder()) if (enabled(key)) [order addObject:key];
    _order = order;
    if (!_all) {
        // Paint the last usable result before any metadata or image requests.
        BOOL stale = NO;
        for (NSString *key in order) {
            BOOL local = [key isEqual:@"community"] || [key isEqual:@"extract"];
            NSDictionary *entry = local ? nil : cached(_uri,key);
            if (!local && !fresh(entry)) stale = YES;
            NSArray *rows = local ? [self localRows:key] : decodeRows(entry[@"value"]);
            if (rows.count) {
                BOOL forced = !local && [entry[@"date"] doubleValue] < refreshAfter;
                BOOL stop = !stale || (!forced && !SGEnabled(SGMarkBackground));
                [self emit:rows final:stop];
                if (stop) return;
                break;
            }
        }
    }
    [self step:0];
}
@end

void SGMarkLookup(NSString *uri, NSString *name, BOOL all, BOOL refresh, SGMarkReply done) {
    if (!identifier(uri) || !name.length || !SGEnabled(SGMarkLogos)) { done(@[], YES); return; }
    dispatch_async(SGMarkQueue(), ^{
        if (!jobs) {
            jobs = [NSMutableDictionary dictionary];
            volatileCache = [NSCache new]; volatileCache.countLimit = 48;
            refreshAfter = [NSUserDefaults.standardUserDefaults doubleForKey:@"spotifyglass.artistMarks.refreshed"];
        }
        NSUInteger generation = epoch;
        NSArray *key = @[uri,name,@(all),@(refresh),@(generation)];
        SGMarkSearch *search = jobs[key];
        if (search) { [search.listeners addObject:[done copy]]; return; }
        search = [SGMarkSearch new];
        search.uri = uri; search.name = name; search.generation = generation;
        search.all = all; search.refresh = refresh;
        search.listeners = [NSMutableArray arrayWithObject:[done copy]];
        jobs[key] = search;
        [search start];
        dispatch_async(SGMarkQueue(), ^{ prune(); });
    });
}

void SGMarkPresent(NSString *uri, NSString *name, NSDictionary *choice, void (^done)(NSDictionary *, BOOL)) {
    if (!choice[@"provider"]) {
        SGMarkLookup(uri, name, NO, NO, ^(NSArray *rows, BOOL definitive){ done(rows.firstObject,definitive); });
    } else if ([choice[@"provider"] isEqual:@"apple"]) {
        if (!SGEnabled(SGMarkAppleEnabled)) { done(nil,YES); return; }
        // A manual choice is durable, even for volatile Apple pixels. Never
        // substitute a different version if the chosen image disappears.
        SGMarkLookup(uri, name, YES, NO, ^(NSArray *rows, BOOL definitive) {
            for (NSDictionary *row in rows) if ([row[@"provider"] isEqual:@"apple"] && [row[@"url"] isEqual:choice[@"url"]]) {
                NSMutableDictionary *display = row.mutableCopy;
                [display addEntriesFromDictionary:choice];
                done(display, YES); return;
            }
            done(nil,YES);
        });
    } else done(choice,YES);
}
