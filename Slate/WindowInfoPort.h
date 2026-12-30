//
//  WindowInfoPort.h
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

// Lets `Slate --window-info` print the "Current Window Info" text of the Slate that is already running. Only that process
// has Accessibility access, so the command asks it over a local message port. The port exists only inside the user's own
// login session and answers a single, read-only request.
@interface WindowInfoPort : NSObject

// Handles --window-info. Returns the exit status, or -1 if Slate should start normally.
+ (int)runWithArguments:(NSArray *)arguments;

+ (NSDictionary *)replyWithText:(NSString *)text note:(NSString *)note;
+ (NSDictionary *)replyWithError:(NSString *)error;

// Starts answering on the current run loop. The handler returns one of the replies above. Returns nil if the port could
// not be created, for example because another Slate has it.
- (id)initWithName:(NSString *)name handler:(NSDictionary *(^)(void))handler;
- (void)invalidate;

// Asks the port with the given name. Returns nil if there is no such port; every other failure is a reply with an error.
+ (NSDictionary *)askPortNamed:(NSString *)name timeout:(NSTimeInterval)timeout;
// Prints a reply and returns the exit status
+ (int)printReply:(NSDictionary *)reply;

@end

extern NSString *const WINDOW_INFO_PORT_NAME;
