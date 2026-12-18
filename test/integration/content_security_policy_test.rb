require "test_helper"

class ContentSecurityPolicyTest < ActionDispatch::IntegrationTest
  test "a first visit's scripts carry the nonce the policy names" do
    get root_path

    nonce = script_nonce
    assert nonce.present?, "a first visit has a blank nonce, which refuses every script: #{policy}"
    assert_select "meta[name=csp-nonce][content=?]", nonce
    assert_select "script[type=importmap][nonce=?]", nonce
    assert_select "script[nonce=?]", nonce, minimum: 2
    assert_select "script:not([nonce])", count: 0
  end

  test "the nonce is kept for the session, as Turbo keeps the first page's policy" do
    get root_path
    first = script_nonce
    get chat_path(Analyst.start)

    assert_equal first, script_nonce
  end

  test "the policy is enforced and keeps the page on its own origin" do
    get root_path

    assert_nil response.headers["Content-Security-Policy-Report-Only"]
    assert_includes policy, "default-src 'self'"
    assert_includes policy, "connect-src 'self'"
    assert_includes policy, "img-src 'self' data:"
    assert_includes policy, "object-src 'none'"
    assert_no_match(/script-src[^;]*unsafe-inline/, policy)
  end

  test "inline styles are allowed, for Poetry's style attributes and a streamed chart's colors" do
    get root_path

    assert_includes policy, "style-src 'self' 'unsafe-inline'"
  end

  private

  def policy
    response.headers["Content-Security-Policy"].to_s
  end

  def script_nonce
    policy[/script-src 'self' 'nonce-([^']*)'/, 1]
  end
end
