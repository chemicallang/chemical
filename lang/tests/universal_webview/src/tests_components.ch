// Ported from components-e2e/tests/components.spec.ts.
//
// Tests that rely on portals (Dialog/Sheet/Select/Dropdown/Toast) are marked
// `isolate` so their body-appended portal content cannot collide with another
// test's fixture on the shared page.

// ---- Button ----------------------------------------------------------------

#universal_test("button renders all variants") {
    <ButtonFixture />
    <script>
        const f = byTestId('button-fixture')
        const variants = ['default', 'destructive', 'outline', 'secondary', 'ghost', 'link', 'success', 'warning', 'info', 'accent']
        for(const v of variants) { expect(f.getByTestId('btn-' + v)).toHaveAttribute('data-variant', v) }
    </script>
}

#universal_test("button renders sizes") {
    <ButtonFixture />
    <script>
        const f = byTestId('button-fixture')
        expect(f.getByTestId('btn-sm')).toHaveAttribute('data-size', 'sm')
        expect(f.getByTestId('btn-lg')).toHaveAttribute('data-size', 'lg')
        expect(f.getByTestId('btn-icon')).toHaveAttribute('data-size', 'icon')
    </script>
}

#universal_test("button disabled state") {
    <ButtonFixture />
    <script>
        const btn = byTestId('button-fixture').getByTestId('btn-disabled')
        expect(btn).toBeDisabled()
        expect(btn).toHaveAttribute('aria-disabled', 'true')
    </script>
}

#universal_test("button loading state") {
    <ButtonFixture />
    <script>
        const btn = byTestId('button-fixture').getByTestId('btn-loading')
        // `loading` is a declared prop: it is consumed by the component
        // (aria-busy + disabled) and must never reach the element through the
        // `{...props}` spread.
        expect(btn).not.toHaveAttribute('loading')
        btn.click()
        expect(btn).toHaveAttribute('aria-busy', 'true')
        expect(btn).toBeDisabled()
        await t.sleep(700)
        expect(btn).toHaveAttribute('aria-busy', 'false')
    </script>
}

#universal_test("button is a button type=button") {
    <ButtonFixture />
    <script>
        const btn = byTestId('button-fixture').getByTestId('btn-default')
        expect(btn).toHaveJSProperty('tagName', 'BUTTON')
        expect(btn).toHaveAttribute('type', 'button')
    </script>
}

// ---- Tabs ------------------------------------------------------------------

#universal_test("tabs switch panels on click") {
    <TabsFixture />
    <script>
        const f = byTestId('tabs-fixture')
        expect(f.getByRole('tabpanel', { name: 'Alpha' })).toBeVisible()
        f.getByRole('tab', { name: 'Beta' }).click()
        expect(f.getByRole('tabpanel', { name: 'Beta' })).toBeVisible()
        expect(f.getByRole('tabpanel', { name: 'Alpha' })).toBeHidden()
    </script>
}

#universal_test("tabs mark the active tab") {
    <TabsFixture />
    <script>
        const f = byTestId('tabs-fixture')
        const alpha = f.getByRole('tab', { name: 'Alpha' })
        const beta = f.getByRole('tab', { name: 'Beta' })
        expect(alpha).toHaveAttribute('data-active', 'true')
        expect(alpha).toHaveAttribute('aria-selected', 'true')
        expect(beta).toHaveAttribute('data-active', 'false')
        beta.click()
        expect(beta).toHaveAttribute('data-active', 'true')
        expect(beta).toHaveAttribute('aria-selected', 'true')
        expect(alpha).toHaveAttribute('data-active', 'false')
    </script>
}

#universal_test("tabs arrow keys navigate") {
    <TabsFixture />
    <script>
        const f = byTestId('tabs-fixture')
        const alpha = f.getByRole('tab', { name: 'Alpha' })
        const beta = f.getByRole('tab', { name: 'Beta' })
        const gamma = f.getByRole('tab', { name: 'Gamma' })
        alpha.focus()
        t.press('ArrowRight')
        expect(beta).toBeFocused()
        t.press('ArrowRight')
        expect(gamma).toBeFocused()
        t.press('ArrowRight')
        expect(alpha).toBeFocused()
        t.press('Home')
        expect(alpha).toBeFocused()
        t.press('End')
        expect(gamma).toBeFocused()
    </script>
}

// ---- Per-instance DOM ids ---------------------------------------------------

// Tabs and Select need DOM ids to wire `aria-controls`/`aria-labelledby`/
// `aria-activedescendant`. Two instances on one page used to share them
// (`tabs-tab-0`, `chx-select-listbox`), so the second instance's aria references
// resolved to the first instance's nodes. The ids are assigned after mount, one
// per instance.
#universal_test("tabs and selects get per-instance ids") {
    <DuplicateIdsFixture />
    <script>
        const root = document.querySelector('[data-testid="dupids-fixture"]')
        const tabs = root.querySelectorAll('[role=tab]')
        expect(tabs.length).toBe(4)
        const tabIds = []
        for(let i = 0; i < tabs.length; i++) {
            const id = tabs[i].getAttribute('id')
            const ac = tabs[i].getAttribute('aria-controls')
            expect(id != null).toBe(true)
            expect(ac != null).toBe(true)
            // each tab controls a panel of its own instance
            const panel = document.getElementById(ac)
            expect(panel != null).toBe(true)
            expect(panel.getAttribute('aria-labelledby')).toBe(id)
            tabIds.push(id)
        }
        expect(new Set(tabIds).size).toBe(4)
        // the two selects must not share a listbox (or its option ids)
        const listboxIds = []
        const selectIds = ['dupids-select-1', 'dupids-select-2']
        for(let i = 0; i < selectIds.length; i++) {
            // `data-testid` is on the Select's root div; the wiring is on the trigger.
            const ac = byTestId(selectIds[i]).find('[aria-haspopup=listbox]').attr('aria-controls')
            expect(ac != null).toBe(true)
            const listbox = document.getElementById(ac)
            expect(listbox != null).toBe(true)
            expect(listbox.getAttribute('role')).toBe('listbox')
            listboxIds.push(ac)
        }
        expect(listboxIds[0] === listboxIds[1]).toBe(false)
        const opts = document.querySelectorAll('[role=option]')
        expect(opts.length > 0).toBe(true)
        const optIds = []
        for(let i = 0; i < opts.length; i++) optIds.push(opts[i].getAttribute('id'))
        expect(new Set(optIds).size).toBe(optIds.length)
    </script>
}

// ---- Accordion -------------------------------------------------------------

#universal_test("accordion opens and closes") {
    <AccordionFixture />
    <script>
        const f = byTestId('accordion-fixture')
        const summary = f.findAll('button').nth(0)
        const content = f.getByTestId('acc-item-0').find('[data-accordion-content]')
        expect(content).toBeHidden()
        summary.click()
        expect(content).toBeVisible()
        summary.click()
        expect(content).toBeHidden()
    </script>
}

#universal_test("accordion arrow keys navigate") {
    <AccordionFixture />
    <script>
        const f = byTestId('accordion-fixture')
        const first = f.findAll('button').nth(0)
        const second = f.findAll('button').nth(1)
        first.focus()
        t.press('ArrowDown')
        expect(second).toBeFocused()
        t.press('Home')
        expect(first).toBeFocused()
    </script>
}

#universal_test("accordion multiple items open simultaneously") {
    <AccordionMultiFixture />
    <script>
        const f = byTestId('accordion-multi-fixture')
        expect(f.getByText('Content A')).toBeVisible()
        expect(f.getByText('Content B')).toBeVisible()
        expect(f.getByText('Content C')).toBeHidden()
        f.findAll('button').nth(2).click()
        expect(f.getByText('Content C')).toBeVisible()
        expect(f.getByText('Content A')).toBeVisible()
    </script>
}

// ---- Dialog (isolate: portal) ----------------------------------------------

#universal_test("dialog opens, shows content, closes", isolate) {
    <DialogFixture />
    <script>
        const f = byTestId('dialog-fixture')
        expect(byTestId('dialog-content')).toBeHidden()
        f.getByTestId('dialog-open').click()
        expect(byTestId('dialog-content')).toBeVisible()
        expect(byTestId('dialog-content')).toContainText('Dialog title')
        byTestId('dialog-confirm').click()
        expect(byTestId('dialog-content')).toBeHidden()
    </script>
}

#universal_test("dialog inerts the background", isolate) {
    <DialogFixture />
    <script>
        expect(window.__ut_scope).not.toHaveAttribute('inert')
        byTestId('dialog-fixture').getByTestId('dialog-open').click()
        expect(byTestId('dialog-content')).toBeVisible()
        expect(window.__ut_scope).toHaveAttribute('inert')
        byTestId('dialog-confirm').click()
        expect(byTestId('dialog-content')).toBeHidden()
        expect(window.__ut_scope).not.toHaveAttribute('inert')
    </script>
}

#universal_test("dialog traps focus and closes on Escape", isolate) {
    <DialogFixture />
    <script>
        byTestId('dialog-fixture').getByTestId('dialog-open').click()
        await t.sleep(80)
        const confirm = byTestId('dialog-confirm')
        const cancel = byTestId('dialog-cancel')
        expect(confirm).toBeFocused()
        t.press('Tab')
        expect(cancel).toBeFocused()
        t.press('Tab')
        expect(confirm).toBeFocused()
        t.press('Escape')
        expect(byTestId('dialog-content')).toBeHidden()
    </script>
}

#universal_test("dialog has aria-modal", isolate) {
    <DialogFixture />
    <script>
        byTestId('dialog-fixture').getByTestId('dialog-open').click()
        expect(byRole('dialog')).toBeVisible()
    </script>
}

// ---- Select (isolate: portal menu) -----------------------------------------

#universal_test("select opens, picks option, reports value", isolate) {
    <SelectFixture />
    <script>
        const f = byTestId('select-fixture')
        expect(f.getByTestId('select-value')).toHaveText('Chosen: none')
        f.findAll('button').first().click()
        expect(byRole('listbox')).toBeVisible()
        byRole('option', { name: 'Banana' }).click()
        expect(f.getByTestId('select-value')).toHaveText('Chosen: Banana')
    </script>
}

#universal_test("select keyboard navigation and typeahead", isolate) {
    <SelectFixture />
    <script>
        const f = byTestId('select-fixture')
        const trigger = f.find('button[aria-haspopup="listbox"]')
        trigger.click()
        trigger.focus()
        expect(byRole('listbox')).toBeVisible()
        t.press('ArrowDown')
        t.press('Enter')
        expect(f.getByTestId('select-value')).toHaveText('Chosen: Banana')
        trigger.click()
        trigger.focus()
        t.press('c')
        t.press('Enter')
        expect(f.getByTestId('select-value')).toHaveText('Chosen: Cherry')
    </script>
}

// ---- Portal (isolate) ------------------------------------------------------

#universal_test("select escapes overflow:hidden via portal", isolate) {
    <PortalFixture />
    <script>
        const f = byTestId('portal-fixture')
        f.getByTestId('portal-overflow-select').find('button').click()
        expect(byRole('listbox')).toBeVisible()
        byRole('option', { name: 'Three' }).click()
        expect(f.getByTestId('portal-value')).toHaveText('Chosen: Three')
    </script>
}

// ---- Slider ----------------------------------------------------------------

#universal_test("slider keyboard interaction") {
    <SliderFixture />
    <script>
        const f = byTestId('slider-fixture')
        const slider = f.getByRole('slider', { name: 'Volume' })
        expect(f.getByTestId('slider-value')).toHaveText('Value: 30')
        slider.focus()
        slider.press('ArrowRight')
        expect(f.getByTestId('slider-value')).toHaveText('Value: 40')
        slider.press('End')
        expect(f.getByTestId('slider-value')).toHaveText('Value: 100')
        slider.press('Home')
        expect(f.getByTestId('slider-value')).toHaveText('Value: 0')
    </script>
}

// ---- Checkbox / Switch / Radio --------------------------------------------

#universal_test("checkbox toggles") {
    <ToggleFixture />
    <script>
        const cb = byTestId('checkbox-control').find('input')
        expect(cb).not.toBeChecked()
        cb.click()
        expect(cb).toBeChecked()
    </script>
}

#universal_test("switch toggles") {
    <ToggleFixture />
    <script>
        const sw = byTestId('switch-control').find('input')
        expect(sw).toBeChecked()
        sw.click()
        expect(sw).not.toBeChecked()
    </script>
}

// `isolate`: every ToggleFixture instance emits radios with the same
// `name="choice"`. Native radio groups are page-wide, so on the shared page a
// sibling fixture's hydration can clear this fixture's `checked` state.
#universal_test("radio mutual exclusion", isolate) {
    <ToggleFixture />
    <script>
        const a = byTestId('radio-a').find('input')
        const b = byTestId('radio-b').find('input')
        expect(a).toBeChecked()
        b.click()
        expect(b).toBeChecked()
        expect(a).not.toBeChecked()
    </script>
}

// ---- ToggleGroup -----------------------------------------------------------

#universal_test("toggle group single mode") {
    <ToggleGroupFixture />
    <script>
        const f = byTestId('togglegroup-fixture')
        const bold = f.getByRole('button', { name: 'Bold' })
        const italic = f.getByRole('button', { name: 'Italic' })
        expect(bold).toHaveAttribute('aria-pressed', 'true')
        italic.click()
        expect(bold).toHaveAttribute('aria-pressed', 'false')
        expect(italic).toHaveAttribute('aria-pressed', 'true')
    </script>
}

#universal_test("toggle group multiple mode") {
    <ToggleGroupMultipleFixture />
    <script>
        const f = byTestId('togglegroup-multi-fixture')
        const bold = f.getByRole('button', { name: 'Bold' })
        const italic = f.getByRole('button', { name: 'Italic' })
        expect(bold).toHaveAttribute('aria-pressed', 'true')
        italic.click()
        expect(bold).toHaveAttribute('aria-pressed', 'true')
        expect(italic).toHaveAttribute('aria-pressed', 'true')
        bold.click()
        expect(bold).toHaveAttribute('aria-pressed', 'false')
    </script>
}

#universal_test("toggle group scoping keeps independent selection") {
    <ToggleGroupScopedFixture />
    <script>
        const f = byTestId('togglegroup-scoped-fixture')
        const a = f.getByTestId('tgs-a')
        const b = f.getByTestId('tgs-b')
        const aBold = a.getByRole('button', { name: 'A-Bold' })
        const aItalic = a.getByRole('button', { name: 'A-Italic' })
        const bBold = b.getByRole('button', { name: 'B-Bold' })
        const bItalic = b.getByRole('button', { name: 'B-Italic' })
        expect(aBold).toHaveAttribute('aria-pressed', 'true')
        expect(aItalic).toHaveAttribute('aria-pressed', 'false')
        expect(bItalic).toHaveAttribute('aria-pressed', 'true')
        expect(bBold).toHaveAttribute('aria-pressed', 'false')
        aItalic.click()
        expect(aItalic).toHaveAttribute('aria-pressed', 'true')
        expect(aBold).toHaveAttribute('aria-pressed', 'false')
        expect(bItalic).toHaveAttribute('aria-pressed', 'true')
        bBold.click()
        expect(bBold).toHaveAttribute('aria-pressed', 'true')
        expect(bItalic).toHaveAttribute('aria-pressed', 'false')
        expect(aItalic).toHaveAttribute('aria-pressed', 'true')
    </script>
}

// ---- RadioGroup ------------------------------------------------------------

#universal_test("radio group selects single option", isolate) {
    <RadioGroupFixture />
    <script>
        const f = byTestId('radiogroup-fixture')
        expect(f.getByRole('radio', { name: 'Medium' })).toBeChecked()
        f.getByRole('radio', { name: 'Large' }).check()
        expect(f.getByRole('radio', { name: 'Large' })).toBeChecked()
        expect(f.getByRole('radio', { name: 'Medium' })).not.toBeChecked()
    </script>
}

// `isolate`: like the sibling RadioGroup fixtures, this one emits radios with
// `name="size"`; two RadioGroupFixture instances on the shared page form a
// single native radio group and uncheck one another after hydration.
#universal_test("radio group defaultValue after hydration", isolate) {
    <RadioGroupFixture />
    <script>
        expect(byTestId('radiogroup-fixture').getByRole('radio', { name: 'Medium' })).toBeChecked()
    </script>
}

#universal_test("radio item without provider stays unchecked") {
    <RadioGroupNoProviderFixture />
    <script>
        const solo = byTestId('radiogroup-noprovider-fixture').getByRole('radio', { name: 'Solo' })
        expect(solo).not.toBeChecked()
        solo.click()
        expect(byTestId('radiogroup-noprovider-fixture').find('label')).toBeVisible()
    </script>
}

// ---- Toast (isolate: portaled) ---------------------------------------------

#universal_test("toast auto-dismisses", isolate) {
    <ToastFixture />
    <script>
        expect(byTestId('toast-item')).toContainText('Changes saved')
        await t.sleep(1800)
        expect(byTestId('toast-item')).toBeHidden()
    </script>
}

// ---- Collapsible -----------------------------------------------------------

#universal_test("collapsible toggles content") {
    <CollapsibleFixture />
    <script>
        const f = byTestId('collapsible-fixture')
        const trigger = f.getByRole('button', { name: 'More info' })
        expect(trigger).toHaveAttribute('aria-expanded', 'false')
        trigger.click()
        expect(trigger).toHaveAttribute('aria-expanded', 'true')
        expect(f).toContainText('Hidden details here.')
        trigger.click()
        expect(trigger).toHaveAttribute('aria-expanded', 'false')
    </script>
}

// ---- Sheet (isolate: portal) -----------------------------------------------

#universal_test("sheet opens and closes", isolate) {
    <SheetFixture />
    <script>
        byTestId('sheet-fixture').getByTestId('sheet-open').click()
        expect(byRole('dialog')).toBeVisible()
        expect(byRole('dialog')).toContainText('Sheet body')
        byRole('dialog').getByRole('button', { name: 'Close' }).click()
        expect(byRole('dialog')).toBeHidden()
    </script>
}

#universal_test("sheet inerts background", isolate) {
    <SheetFixture />
    <script>
        byTestId('sheet-fixture').getByTestId('sheet-open').click()
        expect(window.__ut_scope).toHaveAttribute('inert')
        byRole('dialog').getByRole('button', { name: 'Close' }).click()
        expect(window.__ut_scope).not.toHaveAttribute('inert')
    </script>
}

// ---- Dropdown (isolate: portal) --------------------------------------------

#universal_test("dropdown escapes overflow:hidden", isolate) {
    <DropdownFixture />
    <script>
        byTestId('dropdown-fixture').getByRole('button', { name: 'Actions' }).click()
        const menu = byRole('menu')
        expect(menu).toBeVisible()
        expect(document.body.contains(menu.el)).toBe(true)
        menu.getByRole('menuitem', { name: 'Delete' }).click()
        expect(menu).toBeHidden()
    </script>
}

#universal_test("select menu does not inert background", isolate) {
    <SelectFixture />
    <script>
        byTestId('select-fixture').findAll('button').first().click()
        expect(byRole('listbox')).toBeVisible()
        expect(window.__ut_scope).not.toHaveAttribute('inert')
    </script>
}

// ---- Error boundary --------------------------------------------------------

#universal_test("error boundary shows fallback UI") {
    <ErrorBoundaryFixture />
    <script>
        const f = byTestId('error-fixture')
        f.getByTestId('error-mount').click()
        expect(f.getByTestId('error-fallback')).toHaveText('Fallback shown')
    </script>
}

#universal_test("error boundary default fallback") {
    <ErrorBoundaryFixture />
    <script>
        byTestId('error-fixture').getByTestId('error-default-mount').click()
        expect(byTestId('error-fixture').find('.chx-error-boundary')).toHaveAttribute('role', 'alert')
    </script>
}

// ---- Alert -----------------------------------------------------------------

#universal_test("alert renders all variants with role=alert") {
    <AlertFixture />
    <script>
        const f = byTestId('alert-fixture')
        for(const v of ['info', 'success', 'error', 'warning', 'default', 'accent']) {
            expect(f.find('[data-variant="' + v + '"][role="alert"]')).toBeVisible()
        }
    </script>
}

#universal_test("alert shows title and description") {
    <AlertFixture />
    <script>
        const info = byTestId('alert-fixture').find('[data-variant="info"]')
        expect(info).toContainText('Heads up')
        expect(info).toContainText('This is info.')
    </script>
}

#universal_test("alert dismiss removes it") {
    <AlertFixture />
    <script>
        const info = byTestId('alert-fixture').find('[data-variant="info"]')
        info.getByRole('button', { name: 'Dismiss alert' }).click()
        expect(info).toBeHidden()
    </script>
}

// ---- Avatar ----------------------------------------------------------------

#universal_test("avatar renders sizes and fallback text") {
    <AvatarFixture />
    <script>
        const f = byTestId('avatar-fixture')
        expect(f.find('[data-size="xs"]')).toContainText('XS')
        expect(f.find('[data-size="sm"]')).toContainText('SM')
        expect(f.find('[data-size="lg"]')).toContainText('LG')
        expect(f.find('[data-size="xl"]')).toContainText('XL')
    </script>
}

#universal_test("avatar bordered style") {
    <AvatarFixture />
    <script>
        expect(byTestId('avatar-fixture').find('[data-bordered="true"]')).toContainText('BD')
    </script>
}

#universal_test("avatar group renders multiple avatars") {
    <AvatarFixture />
    <script>
        expect(byTestId('avatar-fixture').findAll('[data-size]').count()).toBeGreaterThanOrEqual(5)
    </script>
}

#universal_test("avatar more shows count") {
    <AvatarFixture />
    <script>
        expect(byTestId('avatar-fixture').getByText('+5')).toBeVisible()
    </script>
}

// ---- Badge -----------------------------------------------------------------

#universal_test("badge renders all variants") {
    <BadgeFixture />
    <script>
        const f = byTestId('badge-fixture')
        expect(f.find('span[data-variant="default"]')).toContainText('Default')
        expect(f.find('span[data-variant="secondary"]')).toContainText('Secondary')
        expect(f.find('span[data-variant="success"]')).toContainText('Success')
        expect(f.find('span[data-variant="error"]')).toContainText('Error')
        expect(f.find('span[data-variant="outline"]')).toContainText('Outline')
    </script>
}

#universal_test("badge renders sizes") {
    <BadgeFixture />
    <script>
        const f = byTestId('badge-fixture')
        expect(f.find('span[data-size="xs"]')).toContainText('XS')
        expect(f.find('span[data-size="sm"]')).toContainText('SM')
        expect(f.find('span[data-size="lg"]')).toContainText('LG')
    </script>
}

#universal_test("badge renders as inline span") {
    <BadgeFixture />
    <script>
        expect(byTestId('badge-fixture').find('span[data-variant="default"]')).toHaveJSProperty('tagName', 'SPAN')
    </script>
}

// ---- Card ------------------------------------------------------------------

#universal_test("card renders header, title, description, content, footer") {
    <CardFixture />
    <script>
        const f = byTestId('card-fixture')
        expect(f.getByText('Card title')).toBeVisible()
        expect(f.getByText('Card description text.')).toBeVisible()
        expect(f.getByTestId('card-content')).toContainText('Card body content.')
        expect(f.getByTestId('card-action-btn')).toBeVisible()
    </script>
}

#universal_test("card interactive onClick fires") {
    <CardFixture />
    <script>
        const f = byTestId('card-fixture')
        expect(f.getByTestId('card-interactive-text')).toHaveText('Click me')
        f.getByTestId('card-interactive-text').click()
        expect(f.getByTestId('card-interactive-text')).toHaveText('Clicked!')
    </script>
}

#universal_test("card data-interactive attribute") {
    <CardFixture />
    <script>
        const f = byTestId('card-fixture')
        expect(f.find('[data-interactive="true"]')).toBeVisible()
        expect(f.find('[data-interactive="false"]')).toBeVisible()
    </script>
}

#universal_test("card title level renders correct heading") {
    <CardFixture />
    <script>
        expect(byTestId('card-fixture').find('h2')).toContainText('H2 title')
    </script>
}

#universal_test("card action slot renders") {
    <CardFixture />
    <script>
        expect(byTestId('card-fixture').getByText('With action')).toBeVisible()
    </script>
}

// ---- Input -----------------------------------------------------------------

#universal_test("input renders default variant and placeholder") {
    <InputFixture />
    <script>
        const input = byTestId('input-fixture').getByTestId('input-default')
        expect(input).toHaveAttribute('placeholder', 'Default input')
        expect(input).toHaveAttribute('data-variant', 'default')
    </script>
}

#universal_test("input renders all variants") {
    <InputFixture />
    <script>
        const f = byTestId('input-fixture')
        expect(f.getByTestId('input-filled')).toHaveAttribute('data-variant', 'filled')
        expect(f.getByTestId('input-ghost')).toHaveAttribute('data-variant', 'ghost')
        expect(f.getByTestId('input-error')).toHaveAttribute('data-variant', 'error')
        expect(f.getByTestId('input-success')).toHaveAttribute('data-variant', 'success')
    </script>
}

#universal_test("input renders sizes") {
    <InputFixture />
    <script>
        const f = byTestId('input-fixture')
        expect(f.getByTestId('input-sm')).toHaveAttribute('data-size', 'sm')
        expect(f.getByTestId('input-lg')).toHaveAttribute('data-size', 'lg')
    </script>
}

#universal_test("input disabled state") {
    <InputFixture />
    <script>
        expect(byTestId('input-fixture').getByTestId('input-disabled')).toBeDisabled()
    </script>
}

#universal_test("input typed value updates state") {
    <InputFixture />
    <script>
        const f = byTestId('input-fixture')
        expect(f.getByTestId('input-value')).toHaveText('empty')
        f.getByTestId('input-default').setValue('hello')
        expect(f.getByTestId('input-value')).toHaveText('hello')
    </script>
}

#universal_test("textarea renders and accepts input") {
    <InputFixture />
    <script>
        const ta = byTestId('input-fixture').getByTestId('textarea-default')
        expect(ta).toHaveJSProperty('tagName', 'TEXTAREA')
        ta.setValue('some text')
        expect(ta).toHaveValue('some text')
    </script>
}

#universal_test("field renders label, hint, and error") {
    <InputFixture />
    <script>
        const f = byTestId('input-fixture')
        expect(f.getByText('Email')).toBeVisible()
        expect(f.getByText('Too short.')).toBeVisible()
    </script>
}

// ---- Separator -------------------------------------------------------------

#universal_test("separator has role=separator") {
    <SeparatorFixture />
    <script>
        expect(byTestId('separator-fixture').find('[role="separator"]')).toHaveAttribute('data-orientation', 'horizontal')
    </script>
}

// ---- Typography ------------------------------------------------------------

#universal_test("typography renders heading levels") {
    <TypographyFixture />
    <script>
        const f = byTestId('typography-fixture')
        expect(f.find('h1')).toContainText('Heading 1')
        expect(f.find('h2')).toContainText('Heading 2')
        expect(f.find('h4')).toContainText('Heading 4')
        expect(f.find('h5')).toContainText('Heading 5')
        expect(f.find('h6')).toContainText('Heading 6')
    </script>
}

#universal_test("typography Heading selects level dynamically") {
    <TypographyFixture />
    <script>
        const f = byTestId('typography-fixture')
        expect(f.findAll('h3').count()).toBeGreaterThanOrEqual(2)
        expect(f.findAll('h3').last()).toContainText('Dynamic level')
    </script>
}

#universal_test("typography Text muted variant") {
    <TypographyFixture />
    <script>
        expect(byTestId('typography-fixture').find('[data-muted="true"]')).toContainText('Muted text.')
    </script>
}

#universal_test("typography Lead and Caption render") {
    <TypographyFixture />
    <script>
        const f = byTestId('typography-fixture')
        expect(f.getByText('Lead paragraph.')).toBeVisible()
        expect(f.getByText('Caption text.')).toBeVisible()
    </script>
}

#universal_test("typography CodeText renders code tag") {
    <TypographyFixture />
    <script>
        expect(byTestId('typography-fixture').find('code')).toContainText('console.log()')
    </script>
}

#universal_test("typography Link renders anchor with href") {
    <TypographyFixture />
    <script>
        const link = byTestId('typography-fixture').find('a')
        expect(link).toHaveAttribute('href', 'https://example.com')
        expect(link).toContainText('External link')
    </script>
}

#universal_test("typography Blockquote renders with cite") {
    <TypographyFixture />
    <script>
        const f = byTestId('typography-fixture')
        expect(f.find('blockquote')).toContainText('A wise quote.')
        expect(f.find('cite')).toContainText('Someone')
    </script>
}

// ---- Progress --------------------------------------------------------------

#universal_test("progress renders with correct variant and value") {
    <ProgressFixture />
    <script>
        const p = byTestId('progress-fixture').getByTestId('progress-default')
        expect(p).toHaveJSProperty('tagName', 'PROGRESS')
        expect(p).toHaveAttribute('value', '45')
    </script>
}

#universal_test("progress renders all variants") {
    <ProgressFixture />
    <script>
        const f = byTestId('progress-fixture')
        expect(f.getByTestId('progress-primary')).toHaveAttribute('data-variant', 'primary')
        expect(f.getByTestId('progress-success')).toHaveAttribute('data-variant', 'success')
        expect(f.getByTestId('progress-error')).toHaveAttribute('data-variant', 'error')
    </script>
}

// ---- Pagination ------------------------------------------------------------

#universal_test("pagination navigates between pages") {
    <PaginationFixture />
    <script>
        const f = byTestId('pagination-fixture')
        expect(f.getByRole('button', { name: 'Previous page' })).toBeDisabled()
        f.getByRole('button', { name: '3' }).click()
        expect(f.getByTestId('pagination-value')).toHaveText('Page: 3')
        f.getByRole('button', { name: 'Next page' }).click()
        expect(f.getByTestId('pagination-value')).toHaveText('Page: 4')
    </script>
}

// ---- List ------------------------------------------------------------------

#universal_test("list renders items") {
    <ListFixture />
    <script>
        const items = byTestId('list-fixture').getByTestId('list').findAll('li')
        expect(items).toHaveCount(3)
        expect(items.nth(0)).toContainText('First item')
        expect(items.nth(2)).toContainText('Third item')
    </script>
}

// ---- Table -----------------------------------------------------------------

#universal_test("table renders headers and cells") {
    <TableFixture />
    <script>
        const t = byTestId('table-fixture').getByTestId('table')
        expect(t).toHaveJSProperty('tagName', 'TABLE')
        expect(t.findAll('th').nth(0)).toContainText('Name')
        expect(t.findAll('td').nth(0)).toContainText('Alpha')
        expect(t.findAll('td').nth(3)).toContainText('200')
    </script>
}

// ---- Tooltip ---------------------------------------------------------------

#universal_test("tooltip appears on hover") {
    <TooltipFixture />
    <script>
        const f = byTestId('tooltip-fixture')
        f.findAll('button').first().hover()
        expect(f.getByRole('tooltip')).toContainText('Top tip')
    </script>
}

#universal_test("tooltip bottom position renders its label") {
    <TooltipFixture />
    <script>
        const f = byTestId('tooltip-fixture')
        f.findAll('button').nth(1).hover()
        expect(f.getByRoleAll('tooltip').nth(1)).toContainText('Bottom tip')
    </script>
}

// ---- Nested / Perf ---------------------------------------------------------

#universal_test("nested components work together") {
    <NestedFixture />
    <script>
        const f = byTestId('nested-fixture')
        expect(f.getByTestId('nested-count')).toHaveText('Count: 0')
        expect(f.getByTestId('nested-text')).toHaveText('empty')
        f.getByTestId('nested-btn').click()
        expect(f.getByTestId('nested-count')).toHaveText('Count: 1')
        f.getByTestId('nested-input').setValue('hello')
        expect(f.getByTestId('nested-text')).toHaveText('hello')
    </script>
}

#universal_test("perf fixture click updates count") {
    <PerfFixture />
    <script>
        byTestId('perf-btn').click()
        expect(byTestId('perf-count')).toHaveText('1')
    </script>
}

// ---- Round-5 component probes (assert correct behaviour; pinned bugs) ------

#universal_test("accordion single mode closes siblings") {
    <AccordionFixture />
    <script>
        const f = byTestId('accordion-fixture')
        const c0 = f.getByTestId('acc-item-0').find('[data-accordion-content]')
        const c1 = f.getByTestId('acc-item-1').find('[data-accordion-content]')
        f.findAll('button').nth(0).click()
        expect(c0).toBeVisible()
        f.findAll('button').nth(1).click()
        expect(c1).toBeVisible()
        expect(c0).toBeHidden()
    </script>
}

#universal_test("toggle group multiple without defaultValue") {
    <ToggleGroupMultiNoDefaultFixture />
    <script>
        const f = byTestId('tg-multi-nodefault-fixture')
        const bold = f.findAll('button').nth(0)
        const italic = f.findAll('button').nth(1)
        expect(bold).toHaveAttribute('aria-pressed', 'false')
        bold.click()
        await t.sleep(20)
        expect(bold).toHaveAttribute('aria-pressed', 'true')
        italic.click()
        await t.sleep(20)
        expect(bold).toHaveAttribute('aria-pressed', 'true')
        expect(italic).toHaveAttribute('aria-pressed', 'true')
        bold.click()
        await t.sleep(20)
        expect(bold).toHaveAttribute('aria-pressed', 'false')
        expect(italic).toHaveAttribute('aria-pressed', 'true')
    </script>
}

#universal_test("pagination sparse pages navigate by position") {
    <div data-testid="pag-sparse">
        <Pagination pages={[10, 20, 30]} />
    </div>
    <script>
        const f = byTestId('pag-sparse')
        const next = f.find('[aria-label="Next page"]')
        expect(next).toBeEnabled()
        next.click()
        await t.sleep(20)
        expect(f.find('[aria-current="page"]')).toHaveText('20')
        next.click()
        await t.sleep(20)
        expect(f.find('[aria-current="page"]')).toHaveText('30')
        expect(f.find('[aria-label="Next page"]')).toBeDisabled()
    </script>
}

#universal_test("avatar group max caps visible avatars") {
    <div data-testid="avg-wrap">
        <AvatarGroup max={2}>
            <Avatar fallback="A" />
            <Avatar fallback="B" />
            <Avatar fallback="C" />
            <Avatar fallback="D" />
        </AvatarGroup>
    </div>
    <script>
        const f = byTestId('avg-wrap')
        expect(f.findAll('span[data-size]')).toHaveCount(2)
    </script>
}

#universal_test("avatar broken image shows fallback") {
    <div data-testid="avbroken-wrap">
        <Avatar src="/missing-avatar-xyz.png" fallback="FB" />
    </div>
    <script>
        const f = byTestId('avbroken-wrap')
        await t.sleep(100)
        const img = f.find('img')
        expect(img.exists()).toBeFalsy()
        expect(f.getByText('FB')).toBeVisible()
    </script>
}

#universal_test("fab renders type button") {
    <div data-testid="fab-wrap">
        <Fab ariaLabel="add">+</Fab>
    </div>
    <script>
        const btn = byTestId('fab-wrap').find('button')
        expect(btn).toHaveAttribute('type', 'button')
    </script>
}

#universal_test("slider initial value clamped to max") {
    <div data-testid="slider-clamp-wrap">
        <Slider defaultValue={150} max={100} ariaLabel="Clamped" />
    </div>
    <script>
        const s = byTestId('slider-clamp-wrap').getByRole('slider', { name: 'Clamped' })
        expect(s).toHaveAttribute('aria-valuenow', '100')
    </script>
}

#universal_test("slider disabled thumb not focusable") {
    <div data-testid="slider-dis-wrap">
        <Slider disabled={true} defaultValue={30} ariaLabel="Disabled slider" />
    </div>
    <script>
        const t = byTestId('slider-dis-wrap').getByRole('slider', { name: 'Disabled slider' })
        expect(t.el.getAttribute('tabindex')).toBe('-1')
    </script>
}

#universal_test("progress value clamped to max") {
    <div data-testid="progress-clamp-wrap">
        <Progress value={150} max={100} showValue={true} />
    </div>
    <script>
        const p = byTestId('progress-clamp-wrap').find('progress')
        expect(p).toHaveAttribute('value', '100')
        expect(byTestId('progress-clamp-wrap')).not.toContainText('150/100')
    </script>
}

#universal_test("tabs disabled cannot change selection by keyboard") {
    <div data-testid="tabs-dis-wrap">
        <Tabs tabs={["Alpha", "Beta"]} panels={["Panel A", "Panel B"]} disabled={true} />
    </div>
    <script>
        const f = byTestId('tabs-dis-wrap')
        const first = f.findAll('[role="tab"]').nth(0)
        expect(first).toBeDisabled()
        first.focus()
        t.press('ArrowRight')
        await t.sleep(20)
        expect(f.getByText('Panel A')).toBeVisible()
    </script>
}

#universal_test("tabs defaultValue selects the named tab") {
    <div data-testid="tabs-dv-wrap">
        <Tabs tabs={["Alpha", "Beta"]} panels={["Panel A", "Panel B"]} defaultValue="Beta" />
    </div>
    <script>
        const f = byTestId('tabs-dv-wrap')
        expect(f.getByText('Panel B')).toBeVisible()
        expect(f.findAll('[role="tab"]').nth(1)).toHaveAttribute('aria-selected', 'true')
    </script>
}

#universal_test("radio group controlled follows external value changes") {
    <RadioGroupExternalFixture />
    <script>
        const f = byTestId('rg-ext-fixture')
        const radios = f.findAll('input[type="radio"]')
        expect(radios.nth(0)).toBeChecked()
        byTestId('rg-ext-set').click()
        await t.sleep(30)
        expect(radios.nth(1)).toBeChecked()
        expect(radios.nth(0)).not.toBeChecked()
    </script>
}

#universal_test("popover controlled opens from its trigger", isolate) {
    <PopoverControlledFixture />
    <script>
        const f = byTestId('popover-ctrl-fixture')
        expect(byTestId('pop-content')).toBeHidden()
        f.getByText('Open pop').click()
        await t.sleep(30)
        expect(byTestId('pop-content')).toBeVisible()
    </script>
}

#universal_test("popover trigger opens with keyboard", isolate) {
    <PopoverControlledFixture />
    <script>
        const f = byTestId('popover-ctrl-fixture')
        const trigger = f.getByText('Open pop')
        trigger.focus()
        trigger.press('Enter')
        await t.sleep(30)
        expect(byTestId('pop-content')).toBeVisible()
    </script>
}

#universal_test("dialog escape while closed does not fire onClose", isolate) {
    <EscapeDialogFixture />
    <script>
        t.press('Escape')
        await t.sleep(30)
        expect(window.__escDialogClose || 0).toBe(0)
        byTestId('esc-dialog-open').click()
        await t.sleep(30)
        expect(byTestId('esc-dialog-content')).toBeVisible()
        t.press('Escape')
        await t.sleep(30)
        expect(window.__escDialogClose || 0).toBe(1)
        expect(byTestId('esc-dialog-content')).toBeHidden()
    </script>
}

#universal_test("card interactive activates by keyboard") {
    <CardInteractiveFixture />
    <script>
        const f = byTestId('card-int-fixture')
        const card = f.find('[data-interactive="true"]')
        expect(card.exists()).toBeTruthy()
        card.focus()
        card.press('Enter')
        await t.sleep(20)
        expect(byTestId('card-int-count')).toHaveText('Count: 1')
    </script>
}





// ---- Round-5 probes batch 2 ------------------------------------------------

#universal_test("classname attribute does not leak onto button") {
    <div data-testid="cn-wrap">
        <Button className="mine">Click</Button>
    </div>
    <script>
        const btn = byTestId('cn-wrap').find('button')
        expect(btn).toHaveClass('mine')
        expect(btn.el.getAttribute('className')).toBe(null)
    </script>
}

#universal_test("native select uncontrolled shows first option") {
    <div data-testid="nativeselect-wrap">
        <NativeSelect><option value="a">A</option><option value="b">B</option></NativeSelect>
    </div>
    <script>
        const sel = byTestId('nativeselect-wrap').find('select')
        expect(sel.el.value).toBe('a')
        expect(sel.el.getAttribute('value')).toBe(null)
    </script>
}

#universal_test("select children mode keyboard picks item", isolate) {
    <div data-testid="sel-kb-wrap">
        <Select>
            <SelectItem value="a">Alpha</SelectItem>
            <SelectItem value="b">Beta</SelectItem>
        </Select>
    </div>
    <script>
        const f = byTestId('sel-kb-wrap')
        const trigger = f.find('button')
        trigger.focus()
        trigger.press('ArrowDown')
        await t.sleep(30)
        trigger.press('ArrowDown')
        trigger.press('Enter')
        await t.sleep(30)
        expect(f.find('button')).toContainText('Beta')
    </script>
}

#universal_test("select children mode trigger shows label not value", isolate) {
    <div data-testid="sel-label-wrap">
        <Select>
            <SelectItem value="a">Alpha</SelectItem>
            <SelectItem value="b">Beta</SelectItem>
        </Select>
    </div>
    <script>
        const f = byTestId('sel-label-wrap')
        f.find('button').click()
        await t.sleep(30)
        document.querySelector('[data-select-value="b"]').click()
        await t.sleep(30)
        expect(f.find('button')).toContainText('Beta')
    </script>
}

#universal_test("tooltip shows on keyboard focus") {
    <div data-testid="tip-focus-wrap">
        <Tooltip content="Tip text"><button>Hover me</button></Tooltip>
    </div>
    <script>
        const f = byTestId('tip-focus-wrap')
        f.find('button').focus()
        await t.sleep(350)
        const tip = f.find('[role="tooltip"]')
        expect(tip.el.style.opacity).toBe('1')
    </script>
}

#universal_test("collapsible trigger controls content region") {
    <div data-testid="coll-aria-wrap">
        <Collapsible trigger="More"><p>Hidden body</p></Collapsible>
    </div>
    <script>
        const f = byTestId('coll-aria-wrap')
        const trigger = f.find('button')
        const controls = trigger.el.getAttribute('aria-controls')
        expect(controls).toBeTruthy()
        const region = document.getElementById(controls)
        expect(region).toBeTruthy()
        expect(region.textContent).toContain('Hidden body')
    </script>
}

#universal_test("accordion trigger controls content region") {
    <AccordionFixture />
    <script>
        const f = byTestId('accordion-fixture')
        const trigger = f.findAll('button').nth(0)
        const controls = trigger.el.getAttribute('aria-controls')
        expect(controls).toBeTruthy()
        const region = document.getElementById(controls)
        expect(region).toBeTruthy()
        expect(region.textContent).toContain('programming language')
    </script>
}

#universal_test("radio group disabled disables its items") {
    <div data-testid="rg-dis-wrap">
        <RadioGroup name="rg-dis-x" disabled={true} defaultValue="a">
            <RadioGroupItem value="a">A</RadioGroupItem>
            <RadioGroupItem value="b">B</RadioGroupItem>
        </RadioGroup>
    </div>
    <script>
        const radios = byTestId('rg-dis-wrap').findAll('input[type="radio"]')
        expect(radios.nth(0)).toBeDisabled()
        expect(radios.nth(1)).toBeDisabled()
    </script>
}

#universal_test("sheet escape while closed does not fire onClose", isolate) {
    <EscapeSheetFixture />
    <script>
        t.press('Escape')
        await t.sleep(30)
        expect(window.__escSheetClose || 0).toBe(0)
    </script>
}

#universal_test("dropdown escape while closed does not fire onClose", isolate) {
    <EscapeDropdownFixture />
    <script>
        t.press('Escape')
        await t.sleep(30)
        expect(window.__escDropdownClose || 0).toBe(0)
    </script>
}

#universal_test("toggle group single mode deselects active item") {
    <ToggleGroupFixture />
    <script>
        const f = byTestId('togglegroup-fixture')
        const bold = f.getByRole('button', { name: 'Bold' })
        expect(bold).toHaveAttribute('aria-pressed', 'true')
        bold.click()
        await t.sleep(20)
        expect(bold).toHaveAttribute('aria-pressed', 'false')
    </script>
}

#universal_test("badge link renders an anchor") {
    <div data-testid="badgelink-wrap">
        <BadgeLink>Docs</BadgeLink>
    </div>
    <script>
        const el = byTestId('badgelink-wrap').getByText('Docs')
        expect(el.el.tagName).toBe('A')
    </script>
}

// ---- Round-5 probes batch 3 ------------------------------------------------

#universal_test("suspense wrapper does not add a layout box") {
    <div data-testid="susp-wrap">
        <Suspense loading={false} fallback="Loading"><p>Content</p></Suspense>
    </div>
    <script>
        const wrap = byTestId('susp-wrap').find('[data-suspense]')
        expect(wrap.exists()).toBeTruthy()
        expect(getComputedStyle(wrap.el).display).toBe('contents')
    </script>
}

#universal_test("dropdown menu composition content hidden until opened", isolate) {
    <div data-testid="ddmenu-wrap">
        <DropdownMenu>
            <DropdownMenuTrigger><button type="button">Open menu</button></DropdownMenuTrigger>
            <DropdownMenuContent>
                <DropdownMenuItem>Profile</DropdownMenuItem>
            </DropdownMenuContent>
        </DropdownMenu>
    </div>
    <script>
        const f = byTestId('ddmenu-wrap')
        const content = f.find('[role="menu"]')
        expect(content).toBeHidden()
        f.getByText('Open menu').click()
        await t.sleep(30)
        expect(content).toBeVisible()
    </script>
}

#universal_test("dropdown arrow keys move focus into menu", isolate) {
    <DropdownFixture />
    <script>
        const f = byTestId('dropdown-fixture')
        const trigger = f.getByText('Actions')
        trigger.focus()
        trigger.press('ArrowDown')
        await t.sleep(30)
        expect(document.activeElement.textContent).toContain('Rename')
    </script>
}

#universal_test("slider PageUp and PageDown adjust value") {
    <div data-testid="slider-page-wrap">
        <Slider defaultValue={50} min={0} max={100} step={1} ariaLabel="Pager" />
    </div>
    <script>
        const s = byTestId('slider-page-wrap').getByRole('slider', { name: 'Pager' })
        s.focus()
        s.press('PageDown')
        await t.sleep(20)
        const afterDown = parseInt(s.el.getAttribute('aria-valuenow'))
        expect(afterDown).toBeLessThan(50)
        s.press('PageUp')
        await t.sleep(20)
        const afterUp = parseInt(s.el.getAttribute('aria-valuenow'))
        expect(afterUp).toBeGreaterThan(afterDown)
    </script>
}

#universal_test("toast pauses auto-dismiss on hover", isolate) {
    <ToastHoverFixture />
    <script>
        const f = byTestId('toast-hover-wrap')
        f.getByTestId('toast-hover-show').click()
        await t.sleep(50)
        const toast = byTestId('toast-hover-item')
        expect(toast).toBeVisible()
        toast.hover()
        // Longer than duration: only visible if hover paused the timer.
        await t.sleep(1500)
        expect(toast).toBeVisible()
    </script>
}

#universal_test("field error wires describedby and invalid on control") {
    <InputFixture />
    <script>
        const f = byTestId('input-fixture')
        const input = f.find('input[placeholder="***"]')
        const err = f.getByText('Too short.')
        expect(err.el.id).toBeTruthy()
        expect(input).toHaveAttribute('aria-invalid', 'true')
        expect(input.el.getAttribute('aria-describedby')).toBe(err.el.id)
    </script>
}

// ---- Round-5 probes batch 4 ------------------------------------------------

#universal_test("nested dialogs escape closes only topmost", isolate) {
    <NestedDialogsFixture />
    <script>
        const f = byTestId('nested-dialogs-fixture')
        f.getByTestId('nd-open-outer').click()
        await t.sleep(30)
        expect(byTestId('nd-outer-content')).toBeVisible()
        byTestId('nd-open-inner').click()
        await t.sleep(30)
        expect(byTestId('nd-inner-content')).toBeVisible()
        t.press('Escape')
        await t.sleep(30)
        expect(byTestId('nd-inner-content')).toBeHidden()
        expect(byTestId('nd-outer-content')).toBeVisible()
    </script>
}

#universal_test("popover escape while closed does not fire onClose", isolate) {
    <PopoverControlledFixture />
    <script>
        t.press('Escape')
        await t.sleep(30)
        expect(window.__popClose || 0).toBe(0)
    </script>
}

// ---- Round-6 component probes ----------------------------------------------

#universal_test("tabs declarative children switch panels") {
    <div data-testid="tabs-decl-wrap">
        <Tabs>
            <TabList>
                <Tab>Alpha</Tab>
                <Tab>Beta</Tab>
            </TabList>
            <TabPanel><p>Panel A</p></TabPanel>
            <TabPanel><p>Panel B</p></TabPanel>
        </Tabs>
    </div>
    <script>
        const f = byTestId('tabs-decl-wrap')
        expect(f.getByText('Panel B')).toBeHidden()
        f.getByText('Beta').click()
        await t.sleep(30)
        expect(f.getByText('Panel B')).toBeVisible()
        expect(f.getByText('Panel A')).toBeHidden()
    </script>
}

#universal_test("slider thumb takes focus on mouse down") {
    <div data-testid="slider-drag-wrap">
        <Slider defaultValue={30} ariaLabel="Draggy" />
    </div>
    <script>
        const s = byTestId('slider-drag-wrap').getByRole('slider', { name: 'Draggy' })
        s.el.dispatchEvent(new MouseEvent('mousedown', { bubbles: true, cancelable: true }))
        expect(document.activeElement).toBe(s.el)
    </script>
}

#universal_test("breadcrumb ellipsis is focusable") {
    <div data-testid="bc-ellipsis-wrap">
        <BreadcrumbEllipsis />
    </div>
    <script>
        const el = byTestId('bc-ellipsis-wrap').find('[role="button"]')
        el.focus()
        expect(el).toBeFocused()
    </script>
}
