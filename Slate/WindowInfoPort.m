//
//  WindowInfoPort.m
//  Slate
//
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License
//  along with this program.  If not, see http://www.gnu.org/licenses

#import <Cocoa/Cocoa.h>
#import "WindowInfoPort.h"

NSString *const WINDOW_INFO_PORT_NAME = @"com.slate.Slate.window-info";

static NSString *const TEXT = @"text";
static NSString *const NOTE = @"note";
static NSString *const ERROR = @"error";
static const SInt32 REQUEST_WINDOW_INFO = 1;
// Slate waits for every app to describe its windows, and an app that hangs can take seconds
static const NSTimeInterval TIMEOUT = 30;

static void printTo(FILE *stream, NSString *text) {
  fputs([text UTF8String], stream);
}

static CFDataRef answer(CFMessagePortRef port, SInt32 request, CFDataRef data, void *info) {
  // An empty answer tells the other side that the request is not supported
  if (request != REQUEST_WINDOW_INFO) return NULL;
  NSDictionary *(^handler)(void) = (__bridge NSDictionary *(^)(void))info;
  NSData *reply = [NSPropertyListSerialization dataWithPropertyList:handler() format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
  return (CFDataRef)CFBridgingRetain(reply);
}

@implementation WindowInfoPort {
  CFMessagePortRef port;
  NSDictionary *(^handler)(void);
}

+ (int)runWithArguments:(NSArray *)arguments {
  if ([arguments count] < 2 || ![[arguments objectAtIndex:1] isEqualToString:@"--window-info"]) return -1;
  if ([arguments count] > 2) {
    printTo(stderr, @"--window-info takes no arguments. See Slate --help.\n");
    return 2;
  }
  NSDictionary *reply = [self askPortNamed:WINDOW_INFO_PORT_NAME timeout:TIMEOUT];
  return [self printReply:(reply != nil ? reply : [self replyWithError:[self reasonForMissingPort]])];
}

+ (NSString *)reasonForMissingPort {
  pid_t ownPID = [[NSProcessInfo processInfo] processIdentifier];
  NSString *identifier = [[NSBundle mainBundle] bundleIdentifier];
  for (NSRunningApplication *app in (identifier == nil ? @[] : [NSRunningApplication runningApplicationsWithBundleIdentifier:identifier])) {
    if ([app processIdentifier] == ownPID) continue;
    return [NSString stringWithFormat:@"The running Slate (%@) does not answer --window-info. It is probably an older version: quit it and open this one.", [[app bundleURL] path]];
  }
  return @"Slate is not running in this login session. Open Slate and try again.";
}

+ (NSDictionary *)replyWithText:(NSString *)text note:(NSString *)note {
  return note == nil ? @{TEXT: text} : @{TEXT: text, NOTE: note};
}

+ (NSDictionary *)replyWithError:(NSString *)error {
  return @{ERROR: error};
}

- (id)initWithName:(NSString *)name handler:(NSDictionary *(^)(void))aHandler {
  self = [super init];
  if (self) {
    handler = [aHandler copy];
    CFMessagePortContext context = {0, (__bridge void *)handler, CFRetain, CFRelease, NULL};
    port = CFMessagePortCreateLocal(NULL, (__bridge CFStringRef)name, answer, &context, NULL);
    if (port == NULL) return nil;
    CFRunLoopSourceRef source = CFMessagePortCreateRunLoopSource(NULL, port, 0);
    CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopCommonModes);
    CFRelease(source);
  }
  return self;
}

- (void)invalidate {
  if (port == NULL) return;
  CFMessagePortInvalidate(port);
  CFRelease(port);
  port = NULL;
}

- (void)dealloc {
  [self invalidate];
}

+ (NSDictionary *)askPortNamed:(NSString *)name timeout:(NSTimeInterval)timeout {
  CFMessagePortRef remote = CFMessagePortCreateRemote(NULL, (__bridge CFStringRef)name);
  if (remote == NULL) return nil;
  CFDataRef data = NULL;
  SInt32 status = CFMessagePortSendRequest(remote, REQUEST_WINDOW_INFO, NULL, timeout, timeout, kCFRunLoopDefaultMode, &data);
  CFRelease(remote);
  NSData *answer = CFBridgingRelease(data);
  if (status == kCFMessagePortSendTimeout || status == kCFMessagePortReceiveTimeout) {
    return [self replyWithError:@"Slate is running but did not answer in time. It may be busy or waiting for an app that hangs."];
  }
  if (status != kCFMessagePortSuccess) {
    return [self replyWithError:[NSString stringWithFormat:@"Could not ask the running Slate (error %d).", (int)status]];
  }
  id reply = answer == nil ? nil : [NSPropertyListSerialization propertyListWithData:answer options:NSPropertyListImmutable format:NULL error:nil];
  if (![reply isKindOfClass:[NSDictionary class]]) {
    return [self replyWithError:@"The running Slate gave an answer this version does not understand. Quit it and open this one."];
  }
  return reply;
}

+ (int)printReply:(NSDictionary *)reply {
  NSString *text = [reply objectForKey:TEXT];
  if (text == nil) {
    printTo(stderr, [NSString stringWithFormat:@"%@\n", [reply objectForKey:ERROR]]);
    return 2;
  }
  printTo(stdout, text);
  NSString *note = [reply objectForKey:NOTE];
  if (note != nil) printTo(stderr, [NSString stringWithFormat:@"%@\n", note]);
  return 0;
}

@end
