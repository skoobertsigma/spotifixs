#import <Foundation/Foundation.h>
@class SGModRow;

#define SGKeyEchoDiscovery @"spotifyglass.mixdj.discovery"

NSInteger SGEchoDiscoveryLevel(void);
void SGEchoDiscoveryChanged(void);
SGModRow *SGEchoDiscoveryRow(void);
