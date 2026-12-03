#import "ABLog.h"

static NSString *const kLogPath = @"/var/mobile/Library/Logs/BatteryWidgetPlus.log";
static const unsigned long long kMaxLogSize = 512 * 1024;

void ABLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *msg = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSLog(@"[BatteryWidgetPlus] %@", msg);

    static dispatch_queue_t queue;
    static NSDateFormatter *formatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("com.mellamocarl.batterywidgetplus.log", DISPATCH_QUEUE_SERIAL);
        formatter = [NSDateFormatter new];
        formatter.dateFormat = @"yyyy-MM-dd HH:mm:ss";
    });
    NSString *line = [NSString stringWithFormat:@"%@ %@\n", [formatter stringFromDate:[NSDate date]], msg];
    dispatch_async(queue, ^{
        NSFileManager *fm = [NSFileManager defaultManager];
        if ([[fm attributesOfItemAtPath:kLogPath error:nil] fileSize] > kMaxLogSize) {
            [fm removeItemAtPath:kLogPath error:nil];
        }
        NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:kLogPath];
        if (!fh) {
            [line writeToFile:kLogPath atomically:YES encoding:NSUTF8StringEncoding error:nil];
            return;
        }
        [fh seekToEndOfFile];
        [fh writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
        [fh closeFile];
    });
}
