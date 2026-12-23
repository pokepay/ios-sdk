# Pokepay iOS SDK

iOS SDK for Pocket Change Pay (https://pay.pocket-change.jp).

## Document

* https://docs.pokepay.jp/guidelines/app-sdk/swift.html

## Usage

```swift
let client = Pokepay.Client(accessToken: "ZhwMsfoAyWZMGrCAKrrofmwYHV82GkUcf3kYSZYYf1oDKVvFAPIKuefyQoc1KDVr",
                            isMerchant: true,
                            env: .production)

client.getTerminalInfo() { result in
    switch result {
    case .success(let terminal):
        print(terminal)
        // => Terminal(id: "45046d7f-aa33-4d26-8cb0-8971aae5a487", name: "", hardwareId: "4e5c5d18-b27f-4b32-a0e0-e8900686fe23", pushToken: nil, user: Pokepay.User(id: "4abed0cc-6431-446f-aaf5-bebc208d84c1", name: "", isMerchant: true), account: Pokepay.Account(id: "1b4533c0-651c-4e79-8444-346419b18c77", name: "", balance: -15357.0, isSuspended: false, privateMoney: Pokepay.PrivateMoney(id: "090bf006-7450-4ed9-8da1-977ea3ff332c", name: "PocketBank", organization: Pokepay.Organization(code: "pocketchange", name: "ポケットチェンジ"), maxBalance: 30000.0, expirationType: "static")))
    case .failure(let error):
        print(error)
    }
}

// Create a token for sending 108 yen.
client.createToken(108) { result in
    switch result {
    case .success(let token):
        print(token)  // like 'https://www.pokepay.jp/cashtrays/dc204118-9e3b-493c-b396-b9259ce28663'
    case .failure(let error):
        print(error)
    }
}

// Scan a QR code
client.scanToken("https://www.pokepay.jp/cashtrays/dc204118-9e3b-493c-b396-b9259ce28663") { result in
    switch result {
    case .success(let transaction):
        print(transaction)
    case. failure(let error):
        print(error)
    }
}
```

## Environments

Pokepay APIs have multiple server environments for isolation between development ones and production ones. `Pokepay.Client` (and `Pokepay.OAuthClient` / `Pokepay.PKCEOAuthClient`) takes `:env` argument to switch which environment to use.

```swift
// Sandbox (default)
let client = Pokepay.Client(accessToken: "ZhwMsfoAyWZMGrCAKrrofmwYHV82GkUcf3kYSZYYf1oDKVvFAPIKuefyQoc1KDVr",
                            env: .sandbox)
// Production
let client = Pokepay.Client(accessToken: "ZhwMsfoAyWZMGrCAKrrofmwYHV82GkUcf3kYSZYYf1oDKVvFAPIKuefyQoc1KDVr",
                            env: .production)
```

## Authorization

Pokepay API provides OAuth authentication for third-party applications. The SDK supports two ways to log users in:

- **PKCE** (`Pokepay.PKCEOAuthClient`): no client secret. Use this in apps. A client secret shipped inside an app can be extracted from the binary, and whoever holds it can act as your OAuth client.
- **Client secret** (`Pokepay.OAuthClient`): the original flow. It keeps working as before so existing apps need no changes, but new apps should use PKCE.

### Authorization with PKCE

Before you start:

- The OAuth client must be registered as a PKCE client on the Pokepay side. `PKCEOAuthClient` never sends a client secret.
- The redirect URI must have a scheme and a host, like `myapp://oauth/callback`. One without a host, like `com.example.app:/callback`, is rejected.
- `redirectUri` is optional, because Pokepay always redirects to the registered URI. If you pass it, it must be exactly the registered value.

1. Create an authorization request, and keep it until the callback arrives.

```swift
let oauth = Pokepay.PKCEOAuthClient(clientId: clientId, redirectUri: "myapp://oauth/callback", env: .production)
let request = oauth.createAuthorizationRequest()
// request.url => https://www.pokepay.jp/oauth/authorize?client_id=xxxxxxxxxxx&response_type=code&code_challenge=...&code_challenge_method=S256&state=...&redirect_uri=myapp%3A%2F%2Foauth%2Fcallback
```

The SDK does not keep the request: the app holds the `PKCEAuthorizationRequest`, which carries the `state` and `codeVerifier` needed after the callback. If your app may be terminated while the user is in the browser, save it (it is `Codable`) and restore it when the callback arrives. It contains the code verifier, so store it as carefully as a token and discard it once the token is issued.

2. Open `request.url` in a browser session and wait for the user to authorize your app.
3. Pass the callback URL to `request.authorizationCode(from:)`. It checks that the callback belongs to this request and returns the authorization code, or throws a `PKCECallbackError`.
4. Exchange the authorization code and the code verifier for an access token.

For example, with `ASWebAuthenticationSession`:

```swift
import AuthenticationServices
import Pokepay

let session = ASWebAuthenticationSession(url: URL(string: request.url)!, callbackURLScheme: "myapp") { callbackUrl, error in
    guard let callbackUrl = callbackUrl else {
        return  // The user canceled, or the session failed with `error`.
    }
    do {
        let code = try request.authorizationCode(from: callbackUrl)
        oauth.getAccessToken(code: code, codeVerifier: request.codeVerifier) { result in
            switch result {
            case .success(let accessToken):
                print(accessToken)
            case .failure(let error):
                print(error)
            }
        }
    } catch PKCECallbackError.accessDenied {
        print("The user declined.")
    } catch {
        print(error)  // .stateMismatch, .missingCode or .authorizationError("...")
    }
}
session.presentationContextProvider = self  // An ASWebAuthenticationPresentationContextProviding
session.start()
```

A PKCE client cannot redeem delegation codes (`OAuthAPI.Token.ExchangeDelegationCode`) or use token exchange (`OAuthAPI.Token.TokenExchange`): both need a client secret, so `PKCEOAuthClient` offers neither.

### Authorization with a client secret

1. Open Authorization URL in Web browser (like Safari or WKWebView)

```swift
let oauth = Pokepay.OAuthClient(clientId: clientId, clientSecret: clientSecret, env: .production)
let url = oauth.getAuthorizationUrl()
// => https://www.pokepay.jp/oauth/authorize?client_id=xxxxxxxxxxx&response_type=code
```

2. Wait for the user to authorize your app on Pokepay's Web page.
3. Browser redirects to the app with authorization code
4. Exchange the authorization code for an access token

```swift
let accessToken = oauth.getAccessToken(code: code)
// => AccessToken(accessToken: "dXX1Guh7Ze0F_s6L8mAk-t4DXxvO2wd_IwWXbQBGdNo0nkj01tYA9EKY992H_mMP", refreshToken: "XKOfCZmLuRjLggDZzDfz", tokenType: "Bearer", expiresIn: 2591999)
```

### Refreshing access tokens

Every access tokens will be expired. The term is 30 days now, however, it could be shorten in the future. Therefore, please prepare the case when those access tokens are expired and the API server returns 403 Forbidden.

For avoiding reauthentication with OAuth every time, Pokepay returns a refresh token for each access token responses, at a field `refreshToken` in `AccessToken` objects. As `OAuthClient` doesn't store it automatically, storing it at any secure place (like KeyChain) is recommended.

`OAuthClient#refreshAccessToken` (and `PKCEOAuthClient#refreshAccessToken`) is the function to issue another access token with a refresh token:

```swift
oauth.refreshAccessToken(refreshToken: accessToken.refreshToken)
// => AccessToken(accessToken: "gtSn683mul_FFaMlB2jLyOyK-6LJ-u3Qiv-Iiy6cGoJZyKD242xe29BTHEYXXaqj", refreshToken: "-YvJULJ5rEhQ0fY86t80", tokenType: "Bearer", expiresIn: 2591999)
```

Refresh tokens can be used only once. Be sure to update the refresh token after reauthentication.

## APIs

### [Class] Pokepay.Client

#### Options

- `accessToken` (String): An access token to request Pokepay APIs.
- `isMerchant` (Bool): A flag whether access as a merchant. (It should be an error if the access token isn't for merchant one.)
- `env` (Environment Enum): A enum value to specify which environment to use.

### [Method] Client.send(_ request: Request)

Send an HTTP request to APIs and get the response as an object. See [Send requests with Request objects](#Send-requests-with-Request-objects) for details.

### [Method] Client.getTerminalInfo

Get the accessing `Terminal` informations.

### [Method] Client.scanToken(_ token: String, amount: Double? = nil)

Scan a token and make a new transaction via Bank APIs.

### [Method] Client.createToken(_ amount: Double? = nil, description: String? = nil, expiresIn: Int32? = nil)

Make a new token for sending/receiving money, which can be done with `scanToken`.

### [Method] Client.getTokenInfo(_ token: String)

Get informations of the `token` which is created by `createToken` or read with `scanToken`. The result type could be one of `Bill`, `Check` or `Cashtray`.

### [Class] Pokepay.OAuthClient

#### Options

- `clientId` (String): OAuth client ID
- `clientSecret`: OAuth client secret
- `env` (Environment Enum): A enum value to specify which environment to use.

### [Method] OAuthClient.getAuthorizationUrl() -> String

Get the OAuth authorization URL to open with an external browser. (ex. https://www.pokepay.jp/oauth/authorize?client_id=xxxxxxxx&response_type=code)

### [Method] OAuthClient.getAccessToken(code: String)

Exchange authorization code, a string in redirection URL, with an access token.

### [Method] OAuthClient.refreshAccessToken(refreshToken: String)

Issue a new access token with a refresh token.

### [Class] Pokepay.PKCEOAuthClient

#### Options

- `clientId` (String): OAuth client ID of a client registered as PKCE
- `redirectUri` (String?): The registered redirect URI. Optional; when given, it is sent with the authorization and token requests and must match the registered value exactly.
- `env` (Environment Enum): A enum value to specify which environment to use.

### [Method] PKCEOAuthClient.createAuthorizationRequest(contact: String? = nil) -> PKCEAuthorizationRequest

Create a `PKCEAuthorizationRequest` with a fresh code verifier and state. Open its `url` with a browser.

### [Method] PKCEOAuthClient.getAccessToken(code: String, codeVerifier: String)

Exchange authorization code, taken from the callback URL with `PKCEAuthorizationRequest.authorizationCode(from:)`, with an access token. Pass the `codeVerifier` of the same `PKCEAuthorizationRequest`.

### [Method] PKCEOAuthClient.refreshAccessToken(refreshToken: String)

Issue a new access token with a refresh token.

### [Struct] PKCEAuthorizationRequest

What the app keeps between opening the browser and receiving the callback: `url`, `state`, `codeVerifier` and `redirectUri` (all `String`, `redirectUri` optional). It is `Codable` and can be rebuilt with `PKCEAuthorizationRequest(url:state:codeVerifier:redirectUri:)`.

### [Method] PKCEAuthorizationRequest.authorizationCode(from callbackUrl: URL) throws -> String

Return the authorization code in the callback URL, or throw a `PKCECallbackError`:

- `.accessDenied`: The user declined.
- `.authorizationError(String)`: Pokepay reported another error, such as `invalid_request`.
- `.stateMismatch`: The callback's `state` is missing or differs from the request's. Do not use the callback.
- `.missingCode`: The callback has no authorization code.

## Send requests with Request objects

All HTTP requests to RESTful APIs also can be done with request structures defined under `BankAPI` (See Sources/Pokepay/BankAPI/).

```swift
import Pokepay

// Same as Client.getTerminalInfo
let client = Pokepay.Client(accessToken: "ZhwMsfoAyWZMGrCAKrrofmwYHV82GkUcf3kYSZYYf1oDKVvFAPIKuefyQoc1KDVr")
client.send(BankAPI.Terminal.Get()) { result in
    switch result {
    case .success(let terminal):
        print(terminal)
    case .failure(let error):
        print(error)
    }
}
```

## Error handling

```swift
client.send(BankAPI.Terminal.Get()) { result in
    switch result {
    case .success(let response):
        // Success. `response` is a Terminal object.
        print(response)
    case .failure(.responseError(let error as BankAPIError)):
        // Failure with response error. The content of Error object is returned from Bank API.
        switch error {
        case .clientError(let code, let apiError):
            // 4xx error
            print("code: \(code)")
            print("type: \(apiError.type)")
            print("message: \(apiError.message)")
        case .serverError:
            // 5xx error
        default:
            print("Other unknown error.")
        }
    case .failure:
        // Other error, like network disconnected
        print(result)
    }
}
```

## Requirements

* Xcode 15 or later
* iOS 15.0 or later

## Installation

### Carthage

```ruby
github "pokepay/ios-sdk"
```

### CocoaPods

```
pod 'Pokepay'
```

Pokepay depends on [APIKit](https://github.com/ishkawa/APIKit), whose podspec still
declares a minimum deployment target of iOS 9.0. Xcode 26 and later refuse to build
any target below iOS 15.0, so add the following to your `Podfile` to raise it for all
pods:

```ruby
post_install do |installer|
  installer.pods_project.targets.each do |target|
    target.build_configurations.each do |config|
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'
    end
  end
end
```

## Dependencies

* Swift 5.0
* [APIKit](https://github.com/ishkawa/APIKit)

## Copyright

Copyright (c) 2018 Pocket Change, Inc.
