# THE HOOK FOR DELIVERY OUTSIDE THE APP. Every notification passes through
# here once it is committed. There is no email in v1 (an install may have no
# mail server) and no push; a later milestone adds them here, queued as a
# job per notification, and nothing else changes. The bell and the list in
# the app need nothing from here.
class Notifier::Delivery
  def self.deliver(notification)
  end
end
