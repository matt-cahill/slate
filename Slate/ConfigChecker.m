//
//  ConfigChecker.m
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

#import "ConfigChecker.h"
#import "Binding.h"
#import "Constants.h"
#import "Layout.h"
#import "LayoutOperation.h"
#import "ScreenState.h"
#import "SlateConfig.h"

static NSString *const USAGE =
    @"Usage: Slate [--check-config [file]] [--window-info] [--help]\n"
     "\n"
     "Without options, Slate starts as a menu bar app.\n"
     "\n"
     "  --check-config [file]  Check a .slate config file (default: ~/.slate) and list every\n"
     "                         problem as file:line: message. Does not bind keys, move windows\n"
     "                         or affect a running Slate. .slate.js files are not supported.\n"
     "  --window-info          Print the \"Current Window Info\" of the running Slate: the screens and\n"
     "                         the title, screen, size and position of every window. Read-only.\n"
     "  --help                 Show this help.\n"
     "\n"
     "Exit status of --check-config: 0 if no problems were found, 1 if there are problems,\n"
     "2 if the check could not run.\n"
     "Exit status of --window-info: 0 if it was printed, 2 if Slate could not be asked.\n"
     "\n"
     "To apply a changed config, choose \"Relaunch and Load Config\" from Slate's menu.\n";

static void printTo(FILE *stream, NSString *text) {
  fputs([text UTF8String], stream);
}

@implementation ConfigChecker {
  NSMutableArray *problems;
  NSMutableArray *notes;
  NSMutableArray *files;               // paths being read, innermost last
  NSMutableArray *lineNumbers;         // current line in each of files
  NSMutableDictionary *shortcuts;      // shortcut -> location
  NSMutableDictionary *modalStarters;  // shortcut that starts a modal binding -> location
  NSMutableArray *layoutOperations;    // [location, operation], checked once every layout is known
  NSMutableArray *defaults;            // [location, layout or snapshot name]
  NSMutableSet *snapshotNames;
}

@synthesize problems;
@synthesize notes;

- (id)init {
  self = [super init];
  if (self) {
    problems = [NSMutableArray array];
    notes = [NSMutableArray array];
    files = [NSMutableArray array];
    lineNumbers = [NSMutableArray array];
    shortcuts = [NSMutableDictionary dictionary];
    modalStarters = [NSMutableDictionary dictionary];
    layoutOperations = [NSMutableArray array];
    defaults = [NSMutableArray array];
    snapshotNames = [NSMutableSet set];
  }
  return self;
}

+ (int)runWithArguments:(NSArray *)arguments {
  if ([arguments count] < 2) return -1;
  NSString *option = [arguments objectAtIndex:1];
  if ([option isEqualToString:@"--help"] || [option isEqualToString:@"-h"]) {
    printTo(stdout, USAGE);
    return 0;
  }
  if (![option isEqualToString:@"--check-config"]) return -1;
  if ([arguments count] > 3) {
    printTo(stderr, USAGE);
    return 2;
  }

  NSString *path = [([arguments count] == 3 ? [arguments objectAtIndex:2] : @"~/.slate") stringByExpandingTildeInPath];
  if (![path isAbsolutePath]) {
    path = [[[NSFileManager defaultManager] currentDirectoryPath] stringByAppendingPathComponent:path];
  }
  path = [path stringByStandardizingPath];
  if ([path hasSuffix:EXT_JS]) {
    printTo(stderr, @"Only plain .slate files can be checked, because checking a .slate.js file would run its code.\n");
    return 2;
  }
  // Positions and sizes are calculated for the current screens
  [NSApplication sharedApplication];
  if ([[NSScreen screens] count] == 0) {
    printTo(stderr, @"No screens found. Run the check from a logged-in desktop session.\n");
    return 2;
  }

  ConfigChecker *checker = [[ConfigChecker alloc] init];
  if (![checker checkFile:path]) {
    printTo(stderr, [NSString stringWithFormat:@"Could not read %@\n", path]);
    return 2;
  }
  for (NSString *problem in [checker problems]) printTo(stdout, [problem stringByAppendingString:@"\n"]);
  for (NSString *note in [checker notes]) printTo(stdout, [note stringByAppendingString:@"\n"]);
  NSUInteger count = [[checker problems] count];
  if (count == 0) printTo(stdout, @"No problems found.\n");
  else printTo(stdout, [NSString stringWithFormat:@"%lu problem%@ found.\n", (unsigned long)count, (count == 1 ? @"" : @"s")]);
  return count == 0 ? 0 : 1;
}

- (BOOL)checkFile:(NSString *)path {
  // Operations look up layouts and settings in the shared config, so the check has to use it too
  SlateConfig *config = [SlateConfig getInstance];
  [config reset];
  [config setChecker:self];
  @try {
    if (![config loadConfigFileWithPath:path]) return NO;
    [self checkLayoutOperations];
    [self checkDefaults];
  } @finally {
    [config setChecker:nil];
  }
  return YES;
}

#pragma mark Called by SlateConfig

- (BOOL)beginFile:(NSString *)path {
  if ([files containsObject:path]) {
    [self addProblem:[NSString stringWithFormat:@"'%@' ends up loading itself", path]];
    return NO;
  }
  [files addObject:path];
  [lineNumbers addObject:@0];
  return YES;
}

- (void)endFile {
  [files removeLastObject];
  [lineNumbers removeLastObject];
}

- (void)beginLine {
  NSNumber *next = @([[lineNumbers lastObject] integerValue] + 1);
  [lineNumbers replaceObjectAtIndex:[lineNumbers count] - 1 withObject:next];
}

- (NSString *)location {
  return [NSString stringWithFormat:@"%@:%@", [files lastObject], [lineNumbers lastObject]];
}

- (void)addProblem:(NSString *)message {
  [self addProblem:message at:[self location]];
}

- (void)addProblem:(NSString *)message at:(NSString *)location {
  [problems addObject:[NSString stringWithFormat:@"%@: %@", location, message]];
}

- (void)skipJavaScriptFile:(NSString *)path {
  [notes addObject:[NSString stringWithFormat:@"%@: note: '%@' was not checked, because that would run its code", [self location], path]];
}

- (void)didReadLine:(NSString *)line {
  // A default can also name a snapshot, which only exists once it is taken
  NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"(?<![\\w-])snapshot\\s+(\\S+)" options:0 error:nil];
  for (NSTextCheckingResult *match in [regex matchesInString:line options:0 range:NSMakeRange(0, [line length])]) {
    [snapshotNames addObject:[line substringWithRange:[match rangeAtIndex:1]]];
  }
}

- (void)didLoadBinding:(Binding *)binding {
  NSString *location = [self location];
  NSString *used = nil;
  if ([binding modalKey] == nil) {
    NSString *shortcut = [NSString stringWithFormat:@"%u+%u", (unsigned int)[binding keyCode], (unsigned int)[binding modifiers]];
    used = [shortcuts objectForKey:shortcut];
    if (used == nil) used = [modalStarters objectForKey:shortcut];
    if (used == nil) [shortcuts setObject:location forKey:shortcut];
  } else {
    // The modifiers of a modal binding belong to the key that starts it. Many bindings can share that key.
    NSString *starter = [NSString stringWithFormat:@"%u+%u", [[binding modalKey] unsignedIntValue], (unsigned int)[binding modifiers]];
    NSString *shortcut = [NSString stringWithFormat:@"%@>%u", starter, (unsigned int)[binding keyCode]];
    used = [shortcuts objectForKey:starter];
    if (used == nil) used = [shortcuts objectForKey:shortcut];
    if (used == nil) [shortcuts setObject:location forKey:shortcut];
    if ([modalStarters objectForKey:starter] == nil) [modalStarters setObject:location forKey:starter];
  }
  if (used != nil) [self addProblem:[NSString stringWithFormat:@"Shortcut already used at %@", used]];
}

- (void)didLoadLayoutLine:(NSString *)line {
  Layout *layout = [[Layout alloc] initWithString:line];
  NSMutableArray *operations = [NSMutableArray arrayWithArray:[layout before]];
  for (NSArray *appOperations in [[layout appStates] allValues]) [operations addObjectsFromArray:appOperations];
  [operations addObjectsFromArray:[layout after]];
  for (Operation *operation in operations) [layoutOperations addObject:@[[self location], operation]];
}

- (void)didLoadDefault:(ScreenState *)state {
  [defaults addObject:@[[self location], [state layout]]];
}

- (void)didIgnoreLine:(NSString *)line directive:(NSString *)directive {
  if ([@[CONFIG, BIND, LAYOUT, DEFAULT, ALIAS, SOURCE] containsObject:directive]) {
    [self addProblem:[NSString stringWithFormat:@"Incomplete '%@' line, so Slate ignores it: %@", directive, line]];
  } else {
    [self addProblem:[NSString stringWithFormat:@"Unrecognized directive '%@', so Slate ignores the line: %@", directive, line]];
  }
}

#pragma mark Checks that need the whole config

- (void)checkLayoutOperations {
  for (NSArray *entry in layoutOperations) {
    Operation *operation = [entry objectAtIndex:1];
    @try {
      if ([operation isKindOfClass:[LayoutOperation class]]) {
        // Testing it would test the other layout's operations again, forever if the layouts refer to each other
        NSString *name = [(LayoutOperation *)operation name];
        if ([[[SlateConfig getInstance] layouts] objectForKey:name] == nil) {
          [self addProblem:[NSString stringWithFormat:@"Unrecognized Layout: %@", name] at:[entry objectAtIndex:0]];
        }
      } else {
        [operation testOperation];
      }
    } @catch (NSException *ex) {
      [self addProblem:[NSString stringWithFormat:@"%@: %@", [ex name], [ex reason]] at:[entry objectAtIndex:0]];
    }
  }
}

- (void)checkDefaults {
  if ([defaults count] == 0) return;
  SlateConfig *config = [SlateConfig getInstance];
  [config loadSnapshots];
  for (NSArray *entry in defaults) {
    NSString *name = [entry objectAtIndex:1];
    if ([[config layouts] objectForKey:name] != nil || [[config snapshots] objectForKey:name] != nil || [snapshotNames containsObject:name]) continue;
    [self addProblem:[NSString stringWithFormat:@"No layout or snapshot is named '%@'", name] at:[entry objectAtIndex:0]];
  }
}

@end
