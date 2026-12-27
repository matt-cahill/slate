//
//  ConfigChecker.h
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

#import <Foundation/Foundation.h>

@class Binding;
@class ScreenState;

// Checks a .slate file by loading it with SlateConfig, collecting the errors instead of showing alerts. Nothing is
// bound and no window is moved. While a check runs, SlateConfig calls the methods in the second group below.
@interface ConfigChecker : NSObject

// "file:line: message", in the order the lines appear for each kind of check
@property (readonly) NSArray *problems;
// Things that were not checked
@property (readonly) NSArray *notes;

// Handles --check-config and --help. Returns the exit status, or -1 if Slate should start normally.
+ (int)runWithArguments:(NSArray *)arguments;

// Returns NO if the file could not be read. The result is in problems and notes.
- (BOOL)checkFile:(NSString *)path;

- (BOOL)beginFile:(NSString *)path;
- (void)endFile;
- (void)beginLine;
- (void)addProblem:(NSString *)message;
- (void)skipJavaScriptFile:(NSString *)path;
- (void)didReadLine:(NSString *)line;
- (void)didLoadBinding:(Binding *)binding;
- (void)didLoadLayoutLine:(NSString *)line;
- (void)didLoadDefault:(ScreenState *)state;
- (void)didIgnoreLine:(NSString *)line directive:(NSString *)directive;

@end
