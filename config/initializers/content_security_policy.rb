# Be sure to restart your server when you modify this file.

# The page draws what a model wrote, so the browser is told what the page may
# run and where it may reach: scripts from this app and no inline script
# without the page's nonce, nothing loaded or sent off this origin. A reply
# or a surface that carried a script, or an image pointing at another host,
# is refused by the browser itself.
# https://guides.rubyonrails.org/security.html#content-security-policy-header
Rails.application.configure do
  config.content_security_policy do |policy|
    policy.default_src     :self
    policy.script_src      :self
    # Poetry writes a value that belongs to one instance as a style
    # attribute (a bar's width, a legend swatch's color), and a chart writes
    # a <style> block for its series colors. A surface is rendered in a job
    # and streamed to the page, where there is no request to take a nonce
    # from, so inline styles are allowed as a whole. Stylesheets still come
    # from this app only.
    policy.style_src       :self, :unsafe_inline
    policy.img_src         :self, :data
    policy.font_src        :self, :data
    # Turbo Streams arrive over Action Cable, on this origin.
    policy.connect_src     :self
    policy.object_src      :none
    policy.base_uri        :self
    policy.form_action     :self
    policy.frame_ancestors :none
  end

  # The nonce for the import map and Poetry's color scheme script. It is kept
  # for the session: Turbo does not reload the document, so the policy of the
  # first page stays in force and a nonce made new for every request would
  # stop matching on the next visit. It is written into the session and not
  # read off the session's id, because a first visit has no session yet when
  # the layout asks: the id is blank then, and a blank nonce refuses every
  # script on the page.
  config.content_security_policy_nonce_generator = ->(request) { request.session[:csp_nonce] ||= SecureRandom.base64(16) }
  config.content_security_policy_nonce_directives = %w[script-src]
end
