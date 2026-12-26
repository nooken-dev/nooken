export function setupCopy(container: HTMLElement) {
  const button = container.querySelector<HTMLButtonElement>('[data-done]')!
  const code = container.querySelector('code')!
  const caption = button.querySelector('span') ?? button
  const label = caption.textContent
  let timer: number
  button.hidden = false
  button.addEventListener('click', async () => {
    window.clearTimeout(timer)
    delete button.dataset.copied
    try {
      await navigator.clipboard.writeText(code.textContent ?? '')
      caption.textContent = button.dataset.done!
      button.dataset.copied = ''
    } catch {
      const range = document.createRange()
      range.selectNodeContents(code)
      const selection = window.getSelection()
      selection?.removeAllRanges()
      selection?.addRange(range)
      caption.textContent = button.dataset.manual!
    }
    timer = window.setTimeout(() => {
      caption.textContent = label
      delete button.dataset.copied
    }, 2500)
  })
}
