#import "HAImageEntityCell.h"
#import "HAEntity.h"
#import "HAAuthManager.h"
#import "HADashboardConfig.h"
#import "HATheme.h"

@interface HAImageEntityCell ()
@property (nonatomic, strong) UIImageView *imageView;
@property (nonatomic, strong) NSURLSessionDataTask *imageTask;
@end

@implementation HAImageEntityCell

/// The last picture of each entity. A dashboard rebuild recycles the cells, and
/// without it a card would be empty until its picture has loaded again.
+ (NSCache<NSString *, UIImage *> *)lastPictures {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [[NSCache alloc] init];
        cache.countLimit = 10;
    });
    return cache;
}

- (void)setupSubviews {
    [super setupSubviews];
    self.stateLabel.hidden = YES;

    self.imageView = [[UIImageView alloc] init];
    self.imageView.translatesAutoresizingMaskIntoConstraints = NO;
    self.imageView.contentMode = UIViewContentModeScaleAspectFit;
    self.imageView.clipsToBounds = YES;
    self.imageView.layer.cornerRadius = 8;
    self.imageView.backgroundColor = [HATheme cellBackgroundColor];
    [self.contentView addSubview:self.imageView];

    CGFloat padding = 10.0;
    [NSLayoutConstraint activateConstraints:@[
        [self.imageView.leadingAnchor constraintEqualToAnchor:self.contentView.leadingAnchor constant:padding],
        [self.imageView.trailingAnchor constraintEqualToAnchor:self.contentView.trailingAnchor constant:-padding],
        [self.imageView.topAnchor constraintEqualToAnchor:self.nameLabel.bottomAnchor constant:4],
        [self.imageView.bottomAnchor constraintEqualToAnchor:self.contentView.bottomAnchor constant:-padding],
    ]];
}

- (void)configureWithEntity:(HAEntity *)entity configItem:(HADashboardConfigItem *)configItem {
    [super configureWithEntity:entity configItem:configItem];
    self.stateLabel.hidden = YES;

    [self.imageTask cancel];

    // The old picture stays until the new one has loaded, or the card would blink.
    NSString *picturePath = entity.attributes[@"entity_picture"];
    if ([entity.state isEqualToString:@"unavailable"] || ![picturePath isKindOfClass:[NSString class]] || picturePath.length == 0) {
        self.imageView.image = nil;
        return;
    }

    NSString *entityId = entity.entityId;
    UIImage *lastPicture = entityId ? [[HAImageEntityCell lastPictures] objectForKey:entityId] : nil;
    if (lastPicture) self.imageView.image = lastPicture;

    NSString *serverURL = [[HAAuthManager sharedManager] serverURL];
    if (!serverURL) return;

    NSString *fullURL = [picturePath hasPrefix:@"/"]
        ? [serverURL stringByAppendingString:picturePath]
        : picturePath;

    NSURL *url = [NSURL URLWithString:fullURL];
    if (!url) return;

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    NSString *token = [[HAAuthManager sharedManager] accessToken];
    if (token) [req setValue:[NSString stringWithFormat:@"Bearer %@", token] forHTTPHeaderField:@"Authorization"];

    __weak typeof(self) weakSelf = self;
    self.imageTask = [[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        if (!data) return;
        UIImage *img = [UIImage imageWithData:data];
        if (!img) return;
        if (entityId) [[HAImageEntityCell lastPictures] setObject:img forKey:entityId];
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) s = weakSelf;
            if (s) s.imageView.image = img;
        });
    }];
    [self.imageTask resume];
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self.imageTask cancel];
    self.imageTask = nil;
    self.imageView.image = nil;
}

@end
