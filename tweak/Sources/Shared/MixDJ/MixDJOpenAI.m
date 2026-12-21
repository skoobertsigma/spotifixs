#import "MixDJOpenAI.h"

BOOL SGMixDJValidOpenAIKey(NSString *key) {
    // Reject other providers' credentials, admin keys and header separators before making a request.
    if (![key hasPrefix:@"sk-"] || key.length < 20 || [key hasPrefix:@"sk-ant-"] || [key hasPrefix:@"sk-admin-"]) return NO;
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:
        @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-"];
    return [key rangeOfCharacterFromSet:allowed.invertedSet].location == NSNotFound;
}

NSURLRequest *SGMixDJOpenAIRequest(NSString *instructions, NSDictionary *schema, NSString *prompt, NSString *key) {
    if (!SGMixDJValidOpenAIKey(key)) return nil;
    NSDictionary *format = @{@"type": @"json_schema", @"name": @"echo", @"strict": @YES, @"schema": schema};
    NSDictionary *body = @{@"model": SGMixDJOpenAIModelID, @"store": @NO, @"max_output_tokens": @4096,
                           @"instructions": instructions, @"input": prompt, @"text": @{@"format": format}};
    NSMutableURLRequest *http = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:@"https://api.openai.com/v1/responses"]
                                                      cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:60];
    http.HTTPMethod = @"POST";
    http.HTTPShouldHandleCookies = NO;
    http.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    [http setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [http setValue:[@"Bearer " stringByAppendingString:key] forHTTPHeaderField:@"Authorization"];
    return http.HTTPBody ? http : nil;
}

// Responses may include reasoning items before the assistant message. Never log
// raw output, refusals or provider error messages, which can include user data.
NSDictionary *SGMixDJOpenAIAnswer(id reply, NSString **error) {
    if (error) *error = @"OpenAI returned an invalid answer";
    if (![reply isKindOfClass:NSDictionary.class] || ![reply[@"status"] isEqual:@"completed"] ||
        ![reply[@"output"] isKindOfClass:NSArray.class]) return nil;
    NSMutableString *text = [NSMutableString string];
    for (id item in reply[@"output"]) {
        if (![item isKindOfClass:NSDictionary.class] || ![item[@"type"] isEqual:@"message"]) continue;
        if (![item[@"role"] isEqual:@"assistant"] || ![item[@"content"] isKindOfClass:NSArray.class]) return nil;
        for (id block in item[@"content"]) {
            if (![block isKindOfClass:NSDictionary.class]) return nil;
            if ([block[@"type"] isEqual:@"refusal"]) {
                if (error) *error = @"OpenAI declined";
                return nil;
            }
            if (![block[@"type"] isEqual:@"output_text"] || ![block[@"text"] isKindOfClass:NSString.class]) return nil;
            [text appendString:block[@"text"]];
        }
    }
    if (!text.length) return nil;
    id parsed = [NSJSONSerialization JSONObjectWithData:[text dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if (![parsed isKindOfClass:NSDictionary.class]) return nil;
    if (error) *error = nil;
    return parsed;
}
