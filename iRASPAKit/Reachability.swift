/*************************************************************************************************************
 The MIT License
 
 Copyright (c) 2014-2026 David Dubbeldam, Jocelyne Vreede, Sofia Calero, Thijs J.H. Vlugt.
 
 D.Dubbeldam@uva.nl      http://www.uva.nl/profiel/d/u/d.dubbeldam/d.dubbeldam.html
 J.Vreede@uva.nl      https://www.uva.nl/en/profile/v/r/j.vreede/j.vreede.html
 S.Calero@tue.nl         https://www.tue.nl/en/research/researchers/sofia-calero/
 t.j.h.vlugt@tudelft.nl  http://homepage.tudelft.nl/v9k6y
 
 Permission is hereby granted, free of charge, to any person
 obtaining a copy of this software and associated documentation
 files (the "Software"), to deal in the Software without
 restriction, including without limitation the rights to use,
 copy, modify, merge, publish, distribute, sublicense, and/or sell
 copies of the Software, and to permit persons to whom the
 Software is furnished to do so, subject to the following
 conditions:
 
 The above copyright notice and this permission notice shall be
 included in all copies or substantial portions of the Software.
 
 THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
 EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
 OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
 NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
 HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
 WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
 FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
 OTHER DEALINGS IN THE SOFTWARE.
 *************************************************************************************************************/

import Foundation
import Network

public let ReachabilityChangedNotification = NSNotification.Name("ReachabilityChangedNotification")

/// Modern `Network.NWPathMonitor`-backed reachability observer replacing legacy `SCNetworkReachability`.
public final class Reachability: @unchecked Sendable
{
  public typealias NetworkReachable = (Reachability) -> ()
  public typealias NetworkUnreachable = (Reachability) -> ()
  
  public enum NetworkStatus: CustomStringConvertible
  {
    case notReachable, reachableViaWiFi, reachableViaWWAN
    
    public var description: String
    {
      switch self
      {
      case .reachableViaWWAN: return "Cellular"
      case .reachableViaWiFi: return "WiFi"
      case .notReachable: return "No Connection"
      }
    }
  }
  
  public var whenReachable: NetworkReachable?
  public var whenUnreachable: NetworkUnreachable?
  public var notificationCenter: NotificationCenter = NotificationCenter.default
  
  private let queue: DispatchQueue = DispatchQueue(label: "nl.iRASPA.reachability")
  private var monitor: NWPathMonitor? = nil
  private var notifierRunning: Bool = false
  private var currentStatus: NetworkStatus = .notReachable
  
  public var currentReachabilityStatus: NetworkStatus
  {
    return queue.sync { currentStatus }
  }
  
  public var currentReachabilityString: String
  {
    return "\(currentReachabilityStatus)"
  }
  
  public var isReachable: Bool
  {
    return currentReachabilityStatus != .notReachable
  }
  
  public var isReachableViaWiFi: Bool
  {
    return currentReachabilityStatus == .reachableViaWiFi
  }
  
  public var isReachableViaWWAN: Bool
  {
    return currentReachabilityStatus == .reachableViaWWAN
  }
  
  private var isRunning: Bool
  {
    return queue.sync { notifierRunning }
  }

  public init() {}
  
  deinit
  {
    stopNotifier()
  }
  
  public func startNotifier() throws
  {
    queue.sync {
      guard !notifierRunning else { return }
      let pathMonitor: NWPathMonitor = NWPathMonitor()
      pathMonitor.pathUpdateHandler = { [weak self] path in
        guard let self: Reachability = self, self.notifierRunning else { return }
        let newStatus: NetworkStatus
        if path.status == .satisfied
        {
          newStatus = path.usesInterfaceType(.cellular) ? .reachableViaWWAN : .reachableViaWiFi
        }
        else
        {
          newStatus = .notReachable
        }
        let changed: Bool = (newStatus != self.currentStatus)
        self.currentStatus = newStatus
        if changed
        {
          DispatchQueue.main.async { [weak self] in
            guard let self: Reachability = self, self.isRunning else { return }
            if newStatus != .notReachable
            {
              self.whenReachable?(self)
            }
            else
            {
              self.whenUnreachable?(self)
            }
            self.notificationCenter.post(name: ReachabilityChangedNotification, object: self)
          }
        }
      }
      self.monitor = pathMonitor
      self.notifierRunning = true
      pathMonitor.start(queue: queue)
    }
  }
  
  public func stopNotifier()
  {
    queue.sync {
      monitor?.cancel()
      monitor = nil
      notifierRunning = false
      currentStatus = .notReachable
    }
  }
}
