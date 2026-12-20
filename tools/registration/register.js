const form = document.querySelector('#registration');
const status = document.querySelector('#status');
const button = form.querySelector('button');
const invite = document.querySelector('#invite');
const username = document.querySelector('#username');
const password = document.querySelector('#password');

if (/^#[A-Za-z0-9_-]{32}$/.test(location.hash)) {
  invite.value = location.hash.slice(1);
  history.replaceState(null, '', location.pathname);
  username.focus();
}

const messages = {
  invalid_input: '请检查用户名和密码的格式。',
  invalid_invite: '邀请码无效、已过期或已使用。',
  username_taken: '这个用户名已被使用。请换一个用户名。',
  busy: '正在处理另一项注册，请稍后重试。',
  rate_limit: '尝试次数过多，请一分钟后再试。',
  unavailable: '暂时无法创建账号，请稍后再试。',
  unconfirmed: '服务器暂时无法确认结果。请先尝试登录，若无法登录请联系邀请人。',
};

form.addEventListener('submit', async event => {
  event.preventDefault();
  button.disabled = true;
  status.hidden = false;
  status.removeAttribute('data-error');
  status.textContent = '正在创建账号…';
  try {
    const response = await fetch('/register/account', {
      method: 'POST', headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ invite: invite.value.trim(), username: username.value.trim(), password: password.value }),
    });
    const { code } = await response.json();
    if (response.status === 201 && code === 'created') {
      form.reset();
      form.hidden = true;
      status.textContent = '账号已创建。可以用你刚设置的用户名和密码登录。';
      document.querySelector('.login').focus();
    } else {
      status.setAttribute('data-error', '');
      status.textContent = messages[code] ?? messages.unavailable;
    }
  } catch {
    status.setAttribute('data-error', '');
    status.textContent = messages.unconfirmed;
  } finally {
    button.disabled = false;
  }
});
