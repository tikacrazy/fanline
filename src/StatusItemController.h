#import <Cocoa/Cocoa.h>

NS_ASSUME_NONNULL_BEGIN

@interface StatusItemController : NSObject

@property (nonatomic, copy, nullable) void (^onOpenSettings)(void);
@property (nonatomic, copy, nullable) void (^onCheckForUpdates)(void);

- (instancetype)init;
- (void)closePopover;

@end

NS_ASSUME_NONNULL_END
