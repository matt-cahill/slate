//
//  TestWindowInfoPort.m
//  SlateTests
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

#import <XCTest/XCTest.h>
#import "WindowInfoPort.h"

@interface TestWindowInfoPort : XCTestCase
@end

@implementation TestWindowInfoPort {
  NSString *name;
  WindowInfoPort *port;
}

- (void)setUp {
  // Never the real name, which a running Slate may have
  name = [@"com.slate.SlateTests." stringByAppendingString:[[NSUUID UUID] UUIDString]];
}

- (void)tearDown {
  [port invalidate];
  port = nil;
}

// Asks from another thread, because the port answers on this one
- (NSDictionary *)askWithTimeout:(NSTimeInterval)timeout {
  XCTestExpectation *answered = [self expectationWithDescription:@"answered"];
  __block NSDictionary *reply = nil;
  NSString *portName = name;
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    reply = [WindowInfoPort askPortNamed:portName timeout:timeout];
    [answered fulfill];
  });
  [self waitForExpectations:@[answered] timeout:10];
  return reply;
}

- (void)testAnswersWithCurrentText {
  __block NSInteger count = 0;
  port = [[WindowInfoPort alloc] initWithName:name handler:^NSDictionary *{
    count++;
    return [WindowInfoPort replyWithText:[NSString stringWithFormat:@"Window: 'Ünï – %ld'", (long)count] note:nil];
  }];
  XCTAssertNotNil(port);
  XCTAssertEqualObjects([self askWithTimeout:5], [WindowInfoPort replyWithText:@"Window: 'Ünï – 1'" note:nil]);
  XCTAssertEqualObjects([self askWithTimeout:5], [WindowInfoPort replyWithText:@"Window: 'Ünï – 2'" note:nil]);
}

- (void)testPassesOnErrorsAndNotes {
  __block NSDictionary *next = [WindowInfoPort replyWithError:@"no access"];
  port = [[WindowInfoPort alloc] initWithName:name handler:^NSDictionary *{ return next; }];
  XCTAssertEqualObjects([self askWithTimeout:5], next);
  XCTAssertEqual([WindowInfoPort printReply:next], 2);
  next = [WindowInfoPort replyWithText:@"text\n" note:@"some apps only"];
  XCTAssertEqualObjects([self askWithTimeout:5], next);
  XCTAssertEqual([WindowInfoPort printReply:next], 0);
}

- (void)testMissingPort {
  XCTAssertNil([self askWithTimeout:5]);
  port = [[WindowInfoPort alloc] initWithName:name handler:^NSDictionary *{ return [WindowInfoPort replyWithError:@""]; }];
  XCTAssertNotNil([self askWithTimeout:5]);
  [port invalidate];
  XCTAssertNil([self askWithTimeout:5]);
}

- (void)testSlowAnswerTimesOut {
  port = [[WindowInfoPort alloc] initWithName:name handler:^NSDictionary *{
    [NSThread sleepForTimeInterval:1];
    return [WindowInfoPort replyWithText:@"late" note:nil];
  }];
  NSDictionary *reply = [self askWithTimeout:0.2];
  XCTAssertNotNil(reply);
  XCTAssertNotEqualObjects(reply, [WindowInfoPort replyWithText:@"late" note:nil]);
  XCTAssertEqual([WindowInfoPort printReply:reply], 2);
}

- (void)testArguments {
  XCTAssertEqual([WindowInfoPort runWithArguments:@[@"Slate"]], -1);
  XCTAssertEqual([WindowInfoPort runWithArguments:(@[@"Slate", @"-NSDocumentRevisionsDebugMode", @"YES"])], -1);
  XCTAssertEqual([WindowInfoPort runWithArguments:(@[@"Slate", @"--window-info", @"extra"])], 2);
}

@end
