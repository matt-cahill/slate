//
//  TestConfigChecker.m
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

#import <XCTest/XCTest.h>
#import "ConfigChecker.h"
#import "SlateConfig.h"

@interface TestConfigChecker : XCTestCase
@end

@implementation TestConfigChecker {
  NSString *directory;
}

- (void)setUp {
  directory = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
  [[NSFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:nil];
}

- (void)tearDown {
  [[NSFileManager defaultManager] removeItemAtPath:directory error:nil];
  [[SlateConfig getInstance] reset];
}

- (NSString *)write:(NSArray *)lines to:(NSString *)name {
  NSString *path = [directory stringByAppendingPathComponent:name];
  XCTAssertTrue([[lines componentsJoinedByString:@"\n"] writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:nil]);
  return path;
}

- (ConfigChecker *)check:(NSArray *)lines {
  ConfigChecker *checker = [[ConfigChecker alloc] init];
  XCTAssertTrue([checker checkFile:[self write:lines to:@"test.slate"]]);
  XCTAssertNil([[SlateConfig getInstance] checker]);
  return checker;
}

// Expects exactly one problem, on the given line and containing the given text
- (void)assertLines:(NSArray *)lines failAt:(NSInteger)line with:(NSString *)text {
  NSArray *problems = [[self check:lines] problems];
  XCTAssertEqual([problems count], (NSUInteger)1, @"%@", problems);
  NSString *location = [NSString stringWithFormat:@"test.slate:%ld: ", (long)line];
  XCTAssertTrue([[problems firstObject] containsString:location], @"%@", problems);
  XCTAssertTrue([[problems firstObject] containsString:text], @"%@", problems);
}

- (void)testDefaultConfigHasNoProblems {
  ConfigChecker *checker = [[ConfigChecker alloc] init];
  XCTAssertTrue([checker checkFile:[[NSBundle mainBundle] pathForResource:@"default" ofType:@"slate"]]);
  XCTAssertEqualObjects([checker problems], @[]);
}

- (void)testMissingFile {
  XCTAssertFalse([[[ConfigChecker alloc] init] checkFile:[directory stringByAppendingPathComponent:@"missing"]]);
}

- (void)testListsEveryProblemWithItsLine {
  NSArray *problems = [[self check:@[@"# comment", @"", @"bind nokey:ctrl push left", @"bind a:nomod push left", @"bind b:ctrl nothing"]] problems];
  XCTAssertEqual([problems count], (NSUInteger)3, @"%@", problems);
  XCTAssertTrue([[problems objectAtIndex:0] containsString:@"test.slate:3: "], @"%@", problems);
  XCTAssertTrue([[problems objectAtIndex:1] containsString:@"test.slate:4: "], @"%@", problems);
  XCTAssertTrue([[problems objectAtIndex:2] containsString:@"test.slate:5: "], @"%@", problems);
}

- (void)testIgnoredLines {
  [self assertLines:@[@"bnd a:ctrl push left"] failAt:1 with:@"Unrecognized directive 'bnd'"];
  [self assertLines:@[@"bind a:ctrl"] failAt:1 with:@"Incomplete 'bind'"];
}

- (void)testMissingParameter {
  [self assertLines:@[@"bind a:ctrl nudge +5"] failAt:1 with:@"Invalid Parameters"];
}

- (void)testUnknownNames {
  [self assertLines:@[@"config nosetting true"] failAt:1 with:@"nosetting"];
  [self assertLines:@[@"bind a:ctrl move ${where} 100;100"] failAt:1 with:@"Unrecognized Alias"];
  [self assertLines:@[@"bind a:ctrl layout work"] failAt:1 with:@"work"];
}

- (void)testBadExpressions {
  [self assertLines:@[@"bind a:ctrl move screenOriginX;screenOriginY screenSizeQ;100"] failAt:1 with:@"screenSizeQ"];
  [self assertLines:@[@"bind a:ctrl move 0;0 screenSizeQ;100 99"] failAt:1 with:@"screenSizeQ"];
}

- (void)testDuplicateShortcuts {
  [self assertLines:@[@"bind a:ctrl;cmd push left", @"bind a:cmd;ctrl push right"] failAt:2 with:@"test.slate:1"];
  [self assertLines:@[@"bind a:ctrl,f4 push left", @"bind a:ctrl,f4 push right"] failAt:2 with:@"test.slate:1"];
  [self assertLines:@[@"bind a:ctrl,f4 push left", @"bind f4:ctrl push right"] failAt:2 with:@"test.slate:1"];
  [self assertLines:@[@"bind f4:ctrl push left", @"bind a:ctrl,f4 push right"] failAt:2 with:@"test.slate:1"];
}

- (void)testDifferentShortcuts {
  NSArray *lines = @[@"bind a:ctrl push left", @"bind a:cmd push left", @"bind b:ctrl push left", @"bind a:ctrl,f4 push left", @"bind b:ctrl,f4 push left"];
  XCTAssertEqualObjects([[self check:lines] problems], @[]);
}

- (void)testLayoutsWithoutShortcut {
  [self assertLines:@[@"layout work 'Mail' move 0;0 screenSizeQ;100"] failAt:1 with:@"screenSizeQ"];
  [self assertLines:@[@"layout work BEFORE layout home"] failAt:1 with:@"home"];
  NSArray *lines = @[@"layout work BEFORE layout home", @"layout home BEFORE layout work"];
  XCTAssertEqualObjects([[self check:lines] problems], @[]);
}

- (void)testDefaults {
  [self assertLines:@[@"default noSuchLayoutOrSnapshot count:2"] failAt:1 with:@"noSuchLayoutOrSnapshot"];
  NSArray *lines = @[@"default work count:2", @"default saved count:1", @"layout work 'Mail' push left", @"bind a:ctrl snapshot saved save-to-disk"];
  XCTAssertEqualObjects([[self check:lines] problems], @[]);
}

- (void)testSourcedFiles {
  NSString *other = [self write:@[@"", @"bnd"] to:@"other.slate"];
  NSArray *problems = [[self check:@[[@"source " stringByAppendingString:other], @"bnd"]] problems];
  XCTAssertEqual([problems count], (NSUInteger)2, @"%@", problems);
  XCTAssertTrue([[problems objectAtIndex:0] containsString:@"other.slate:2: "], @"%@", problems);
  XCTAssertTrue([[problems objectAtIndex:1] containsString:@"test.slate:2: "], @"%@", problems);

  NSString *itself = [directory stringByAppendingPathComponent:@"test.slate"];
  [self assertLines:@[[@"source " stringByAppendingString:itself]] failAt:1 with:@"loading itself"];
  [self assertLines:@[@"source /no/such/file"] failAt:1 with:@"/no/such/file"];
  XCTAssertEqualObjects([[self check:@[@"source /no/such/file if_exists"]] problems], @[]);
}

- (void)testJavaScriptIsNotRun {
  NSString *marker = [directory stringByAppendingPathComponent:@"ran"];
  NSString *js = [self write:@[[NSString stringWithFormat:@"slate.shell('/usr/bin/touch %@', true);", marker]] to:@"other.slate.js"];
  ConfigChecker *checker = [self check:@[[@"source " stringByAppendingString:js]]];
  XCTAssertEqualObjects([checker problems], @[]);
  XCTAssertEqual([[checker notes] count], (NSUInteger)1);
  XCTAssertFalse([[NSFileManager defaultManager] fileExistsAtPath:marker]);
}

@end
