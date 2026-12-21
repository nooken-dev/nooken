export function setupCopy(container: HTMLElement) {
  const button = container.querySelector('button')!
  const code = container.querySelector('code')!
  const label = button.textContent
  let timer: number
  button.hidden = false
  button.addEventListener('click', async () => {
    window.clearTimeout(timer)
    try {
      await navigator.clipboard.writeText(code.textContent ?? '')
      button.textContent = button.dataset.done!
    } catch {
      const range = document.createRange()
      range.selectNodeContents(code)
      const selection = window.getSelection()
      selection?.removeAllRanges()
      selection?.addRange(range)
      button.textContent = button.dataset.manual!
    }
    timer = window.setTimeout(() => { button.textContent = label }, 2500)
  })
}
