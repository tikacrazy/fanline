// Draws the 1024x1024 Fanline icon: orange-red rounded square (#EA580C) with a clean 5-blade fan.
// Build and run: clang -fobjc-arc -framework Cocoa scripts/render_icon.m -o /tmp/render_icon && /tmp/render_icon icon.png
// Then: scripts/make_icns.sh icon.png
#import <Cocoa/Cocoa.h>
#import <math.h>

static NSColor *C(CGFloat r, CGFloat g, CGFloat b, CGFloat a) {
    return [NSColor colorWithSRGBRed:r/255.0 green:g/255.0 blue:b/255.0 alpha:a];
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        const CGFloat S = 1024;
        NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                        pixelsWide:S
                                                                        pixelsHigh:S
                                                                     bitsPerSample:8
                                                                   samplesPerPixel:4
                                                                          hasAlpha:YES
                                                                          isPlanar:NO
                                                                    colorSpaceName:NSDeviceRGBColorSpace
                                                                       bytesPerRow:0
                                                                      bitsPerPixel:0];
        [NSGraphicsContext saveGraphicsState];
        [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];

        // Rounded-square background (#EA580C -> #C2410C)
        NSBezierPath *body = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(100, 100, 824, 824) xRadius:185 yRadius:185];
        NSShadow *sh = [NSShadow new];
        sh.shadowColor = [NSColor colorWithWhite:0 alpha:0.35];
        sh.shadowBlurRadius = 28;
        sh.shadowOffset = NSMakeSize(0, -12);
        [NSGraphicsContext saveGraphicsState];
        [sh set];
        [C(234, 88, 12, 1) setFill];
        [body fill];
        [NSGraphicsContext restoreGraphicsState];

        [[[NSGradient alloc] initWithStartingColor:C(249, 115, 22, 1) endingColor:C(194, 65, 12, 1)] drawInBezierPath:body angle:-60];
        [C(255, 255, 255, 0.16) setStroke];
        body.lineWidth = 3;
        [body stroke];

        // Subtle outer fan ring
        CGPoint center = NSMakePoint(512, 512);
        NSBezierPath *ring = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(222, 222, 580, 580)];
        [C(255, 255, 255, 0.14) setStroke];
        ring.lineWidth = 20;
        [ring stroke];

        // 5 curved fan blades
        NSShadow *bladeShadow = [NSShadow new];
        bladeShadow.shadowColor = [NSColor colorWithWhite:0 alpha:0.22];
        bladeShadow.shadowBlurRadius = 14;
        bladeShadow.shadowOffset = NSMakeSize(0, -5);

        [NSGraphicsContext saveGraphicsState];
        [bladeShadow set];
        for (int i = 0; i < 5; i++) {
            NSGraphicsContext *ctx = [NSGraphicsContext currentContext];
            [ctx saveGraphicsState];

            NSAffineTransform *t = [NSAffineTransform transform];
            [t translateXBy:center.x yBy:center.y];
            [t rotateByDegrees:(i * 72.0)];
            [t concat];

            NSBezierPath *blade = [NSBezierPath bezierPath];
            [blade moveToPoint:NSMakePoint(0, 38)];
            [blade curveToPoint:NSMakePoint(18, 258)
                  controlPoint1:NSMakePoint(-58, 120)
                  controlPoint2:NSMakePoint(-46, 232)];
            [blade curveToPoint:NSMakePoint(120, 178)
                  controlPoint1:NSMakePoint(84, 268)
                  controlPoint2:NSMakePoint(132, 224)];
            [blade curveToPoint:NSMakePoint(28, 30)
                  controlPoint1:NSMakePoint(104, 114)
                  controlPoint2:NSMakePoint(64, 58)];
            [blade closePath];

            [C(255, 247, 237, 0.96) setFill];
            [blade fill];
            [ctx restoreGraphicsState];
        }
        [NSGraphicsContext restoreGraphicsState];

        // Center hub
        NSBezierPath *hub = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(center.x - 66, center.y - 66, 132, 132)];
        [C(124, 45, 18, 1) setFill];
        [hub fill];
        [C(255, 247, 237, 1) setStroke];
        hub.lineWidth = 10;
        [hub stroke];

        NSBezierPath *dot = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(center.x - 22, center.y - 22, 44, 44)];
        [C(255, 247, 237, 1) setFill];
        [dot fill];

        [NSGraphicsContext restoreGraphicsState];
        NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        [png writeToFile:[NSString stringWithUTF8String:argc > 1 ? argv[1] : "icon.png"] atomically:YES];
    }
    return 0;
}
