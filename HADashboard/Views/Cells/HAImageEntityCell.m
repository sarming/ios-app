#import "HAImageEntityCell.h"
#import "HAEntity.h"
#import "HAAuthManager.h"
#import "HADashboardConfig.h"
#import "HATheme.h"
#import "HALog.h"

/// The picture loaded last, only to log when a new one comes.
static NSData *lastData;

@interface HAImageEntityCell ()
@property (nonatomic, strong) UIImageView *imageView;
@property (nonatomic, strong) NSURLSessionDataTask *imageTask;
@end

@implementation HAImageEntityCell

/// The last picture of each entity. A dashboard rebuild recycles the cells, and
/// without it a card would be empty until its picture has loaded again. No NSCache:
/// that drops its content when memory is short. Main thread only.
+ (NSMutableDictionary<NSString *, UIImage *> *)lastPictures {
    static NSMutableDictionary *pictures;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        pictures = [NSMutableDictionary dictionary];
    });
    return pictures;
}

/// UIImage decodes only when it is first drawn; do it here, off the main thread.
+ (UIImage *)decodedImageWithData:(NSData *)data {
    UIImage *image = [UIImage imageWithData:data];
    if (!image) return nil;
    UIGraphicsBeginImageContextWithOptions(image.size, NO, image.scale);
    [image drawAtPoint:CGPointZero];
    UIImage *decoded = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return decoded ?: image;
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
        HALogI(@"image", @"%@: cleared, state %@, picture %@", entity.entityId, entity.state, picturePath ? @"set" : @"missing");
        self.imageView.image = nil;
        return;
    }

    NSString *entityId = entity.entityId;
    UIImage *lastPicture = entityId ? [HAImageEntityCell lastPictures][entityId] : nil;
    if (lastPicture) self.imageView.image = lastPicture;
    else HALogI(@"image", @"%@: no last picture", entityId);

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
        if (err.code == NSURLErrorCancelled) return;
        NSInteger status = [resp isKindOfClass:[NSHTTPURLResponse class]] ? [(NSHTTPURLResponse *)resp statusCode] : 0;
        UIImage *img = data ? [HAImageEntityCell decodedImageWithData:data] : nil;
        if (!img) {
            HALogI(@"image", @"%@: not loaded, HTTP %ld, error %ld", entityId, (long)status, (long)err.code);
            return;
        }
        if (![data isEqualToData:lastData]) {
            lastData = data;
            HALogI(@"image", @"%@: new picture, %lu bytes", entityId, (unsigned long)data.length);
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (entityId) [HAImageEntityCell lastPictures][entityId] = img;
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
