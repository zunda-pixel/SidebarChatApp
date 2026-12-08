#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <dlfcn.h>

// This standalone app captures ChatKit's material. It is never linked into SidebarChatApp.
@interface MaterialController : UIViewController
@end
@implementation MaterialController
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIView *field = [self.view viewWithTag:177];
    if (!field) return;
    CGRect r = field.frame;
    NSDictionary *geometry = @{@"x":@(r.origin.x), @"y":@(r.origin.y),
        @"w":@(r.size.width), @"h":@(r.size.height), @"scale":@(self.traitCollection.displayScale)};
    [[NSJSONSerialization dataWithJSONObject:geometry options:0 error:nil]
        writeToFile:[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/geometry.json"] atomically:YES];
}
@end

@interface Experiment : UIResponder <UIApplicationDelegate, UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end
@implementation Experiment
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options { return YES; }
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    MaterialController *controller = [MaterialController new];
    controller.view.backgroundColor = UIColor.systemBackgroundColor;
    self.window.rootViewController = controller;
    dlopen("/System/Library/PrivateFrameworks/ChatKit.framework/ChatKit", RTLD_NOW);
    Class configurationClass = NSClassFromString(@"ChatKit.CKGlassConfiguration");
    SEL factory = NSSelectorFromString(@"entryViewStatic");
    SEL apply = NSSelectorFromString(@"ck_applyGlassConfiguration:");
    SEL getEffect = NSSelectorFromString(@"_glassEffect");
    UIView *field = [UIView new];
    BOOL supported = [configurationClass respondsToSelector:factory]
        && [field respondsToSelector:apply] && [field respondsToSelector:getEffect];
    if (!supported) {
        [@"Unsupported runtime: reference was not captured" writeToFile:
            [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/inspection.txt"]
            atomically:YES encoding:NSUTF8StringEncoding error:nil];
        [self.window makeKeyAndVisible];
        return;
    }
    id configuration = ((id(*)(id,SEL))objc_msgSend)(configurationClass, factory);
    ((void(*)(id,SEL,id))objc_msgSend)(field, apply, configuration);
    id nativeEffect = ((id(*)(id,SEL))objc_msgSend)(field, getEffect);
    UIGlassEffect *candidate = [UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular];
    candidate.interactive = YES;
    NSString *report = [NSString stringWithFormat:@"runtime selectors: YES\nnative equals public regular interactive glass: %@\n",
        [nativeEffect isEqual:candidate] ? @"YES" : @"NO"];
    [report writeToFile:[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/inspection.txt"]
        atomically:YES encoding:NSUTF8StringEncoding error:nil];
    UIView *blue = [UIView new];
    blue.backgroundColor = UIColor.systemBlueColor;
    blue.translatesAutoresizingMaskIntoConstraints = NO;
    [controller.view addSubview:blue];
    field.tag = 177;
    field.translatesAutoresizingMaskIntoConstraints = NO;
    field.cornerConfiguration = [UICornerConfiguration capsuleConfigurationWithMaximumRadius:21];
    [controller.view addSubview:field];
    [NSLayoutConstraint activateConstraints:@[
        [field.leadingAnchor constraintEqualToAnchor:controller.view.leadingAnchor constant:20],
        [field.trailingAnchor constraintEqualToAnchor:controller.view.safeAreaLayoutGuide.trailingAnchor constant:-20],
        [field.bottomAnchor constraintEqualToAnchor:controller.view.bottomAnchor constant:-28],
        [field.heightAnchor constraintEqualToConstant:41],
        [blue.leadingAnchor constraintEqualToAnchor:field.centerXAnchor],
        [blue.trailingAnchor constraintEqualToAnchor:field.trailingAnchor],
        [blue.topAnchor constraintEqualToAnchor:field.topAnchor constant:-41.5],
        [blue.bottomAnchor constraintEqualToAnchor:field.bottomAnchor constant:41.5]
    ]];
    for (NSInteger index = 0; index < 8; index++) {
        UIView *stroke = [UIView new];
        stroke.backgroundColor = UIColor.whiteColor;
        stroke.translatesAutoresizingMaskIntoConstraints = NO;
        [blue addSubview:stroke];
        [NSLayoutConstraint activateConstraints:@[
            [stroke.leadingAnchor constraintEqualToAnchor:blue.leadingAnchor constant:index * 16],
            [stroke.widthAnchor constraintEqualToConstant:4],
            [stroke.topAnchor constraintEqualToAnchor:blue.topAnchor],
            [stroke.bottomAnchor constraintEqualToAnchor:blue.bottomAnchor]
        ]];
    }
    [self.window makeKeyAndVisible];
}
@end

int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(Experiment.class)); }
}
