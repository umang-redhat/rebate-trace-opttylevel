import { LightningElement, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

import getActiveRebatePrograms from '@salesforce/apex/RebateTraceWorkbenchController.getActiveRebatePrograms';
import getPayoutPeriodsForProgram from '@salesforce/apex/RebateTraceWorkbenchController.getPayoutPeriodsForProgram';
import getTracesForProgramAndPeriod from '@salesforce/apex/RebateTraceWorkbenchController.getTracesForProgramAndPeriod';
import createPayoutAdjustmentsForMemberPayouts from '@salesforce/apex/RebateTraceWorkbenchController.createPayoutAdjustmentsForMemberPayouts';

import TITLE from '@salesforce/label/c.RebateWorkbench_Title';
import EMPTY from '@salesforce/label/c.RebateTrace_Empty';
import LOADING from '@salesforce/label/c.RebateTrace_Loading';
import CALC_LABEL from '@salesforce/label/c.RebateTrace_CalculatedRebate';
import OPP_LABEL from '@salesforce/label/c.RebateTrace_Opportunity';
import COL_ROW from '@salesforce/label/c.RebateTrace_Col_Row';
import COL_MEMBER from '@salesforce/label/c.RebateTrace_Col_RebateProgramMember';
import COL_MEMBER_PAYOUT from '@salesforce/label/c.RebateTrace_Col_RebateProgramMemberPayout';
import COL_TYPE_PAYOUT from '@salesforce/label/c.RebateTrace_Col_ProgramRebateTypePayout';
import COL_PAYOUT_SRC from '@salesforce/label/c.RebateTrace_Col_ProgramRebateTypPayoutSrc';
import COL_AGG from '@salesforce/label/c.RebateTrace_Col_RebateMemberProductAggregate';
import COL_REBATE_ATTRS from '@salesforce/label/c.RebateTrace_Col_RebateAttributes';
import COL_TJ from '@salesforce/label/c.RebateTrace_Col_TransactionJournal';
import EMPTY_CELL from '@salesforce/label/c.RebateTrace_EmptyCell';
import SECTION_MEMBER_PAYOUT from '@salesforce/label/c.RebateTrace_Section_MemberPayout';
import SECTION_MEMBER_ONLY from '@salesforce/label/c.RebateTrace_Section_MemberOnly';
import LBL_PROGRAM from '@salesforce/label/c.RebateWorkbench_Program';
import LBL_PERIOD from '@salesforce/label/c.RebateWorkbench_Period';
import LBL_LOAD from '@salesforce/label/c.RebateWorkbench_Load';
import LBL_CREATE from '@salesforce/label/c.RebateWorkbench_CreateAdjustments';
import LBL_SELECT_ROWS from '@salesforce/label/c.RebateWorkbench_SelectRows';
import LBL_MODAL_TITLE from '@salesforce/label/c.RebateWorkbench_ModalTitle';
import LBL_ADJ_AMOUNT from '@salesforce/label/c.RebateWorkbench_AdjAmount';
import LBL_COMMENTS from '@salesforce/label/c.RebateWorkbench_Comments';
import LBL_STATUS from '@salesforce/label/c.RebateWorkbench_Status';
import LBL_SELECT_ALL from '@salesforce/label/c.RebateWorkbench_SelectAll';

const CURRENCY_FORMATTER = new Intl.NumberFormat(undefined, { style: 'currency', currency: 'USD' });
const NO_PAYOUT_KEY = '__no_payout__';

const STATUS_OPTIONS = [
    { label: 'In review', value: 'InReview' },
    { label: 'Approved', value: 'Approved' },
    { label: 'Rejected', value: 'Rejected' }
];

export default class RebateTraceWorkbench extends LightningElement {
    label = {
        title: TITLE,
        loading: LOADING,
        empty: EMPTY,
        calculatedRebate: CALC_LABEL,
        opportunity: OPP_LABEL,
        colRow: COL_ROW,
        colMember: COL_MEMBER,
        colMemberPayout: COL_MEMBER_PAYOUT,
        colTypePayout: COL_TYPE_PAYOUT,
        colPayoutSrc: COL_PAYOUT_SRC,
        colAggregate: COL_AGG,
        colRebateAttributes: COL_REBATE_ATTRS,
        colTransactionJournal: COL_TJ,
        program: LBL_PROGRAM,
        period: LBL_PERIOD,
        load: LBL_LOAD,
        createAdjustments: LBL_CREATE,
        selectRowsHint: LBL_SELECT_ROWS,
        modalTitle: LBL_MODAL_TITLE,
        adjAmount: LBL_ADJ_AMOUNT,
        comments: LBL_COMMENTS,
        status: LBL_STATUS,
        selectAllEligible: LBL_SELECT_ALL
    };

    programOptions = [];
    periodOptions = [];
    selectedProgramId;
    selectedPeriodId;
    periodRows = [];
    payoutSections = [];
    isLoadingPrograms = true;
    isLoadingTrace = false;
    error;
    showAdjustmentModal = false;
    adjustmentAmount;
    adjustmentComments = '';
    adjustmentStatus = 'InReview';

    statusOptions = STATUS_OPTIONS;

    @wire(getActiveRebatePrograms)
    wiredPrograms({ data, error }) {
        this.isLoadingPrograms = false;
        if (data) {
            this.programOptions = data.map((r) => ({ label: r.label, value: r.value }));
            this.error = undefined;
        } else if (error) {
            this.error = error;
            this.programOptions = [];
        }
    }

    get periodDisabled() {
        return !this.selectedProgramId;
    }

    get loadDisabled() {
        return !this.selectedProgramId || !this.selectedPeriodId || this.isLoadingTrace;
    }

    get hasPayoutSections() {
        return this.payoutSections.length > 0;
    }

    get showEmpty() {
        return !this.isLoadingTrace && !this.error && this.periodRows.length === 0 && this._traceLoaded;
    }

    get flatTableRows() {
        return buildWorkbenchFlatRows(this.payoutSections);
    }

    get errorMessage() {
        if (!this.error) {
            return '';
        }
        if (Array.isArray(this.error.body)) {
            return this.error.body.map((e) => e.message).join(', ');
        }
        return this.error.body?.message || this.error.message || 'Unknown error';
    }

    get allEligibleSelected() {
        const eligible = this.periodRows.filter((r) => r.adjustmentEligible);
        if (!eligible.length) {
            return false;
        }
        return eligible.every((r) => r.selected);
    }

    _traceLoaded = false;

    handleProgramChange(event) {
        this.selectedProgramId = event.detail.value;
        this.selectedPeriodId = undefined;
        this.periodOptions = [];
        this.periodRows = [];
        this.payoutSections = [];
        this._traceLoaded = false;
        if (this.selectedProgramId) {
            this.loadPeriods();
        }
    }

    handlePeriodChange(event) {
        this.selectedPeriodId = event.detail.value;
        this.periodRows = [];
        this.payoutSections = [];
        this._traceLoaded = false;
    }

    async loadPeriods() {
        if (!this.selectedProgramId) {
            return;
        }
        try {
            const rows = await getPayoutPeriodsForProgram({ rebateProgramId: this.selectedProgramId });
            this.periodOptions = rows.map((r) => ({ label: r.label, value: r.value }));
        } catch (e) {
            this.error = e;
            this.periodOptions = [];
        }
    }

    async handleLoadTrace() {
        this.error = undefined;
        this.isLoadingTrace = true;
        this._traceLoaded = false;
        try {
            const rows = await getTracesForProgramAndPeriod({
                rebateProgramId: this.selectedProgramId,
                payoutPeriodId: this.selectedPeriodId
            });
            this.periodRows = rows.map((r) => ({ ...r, selected: false }));
            this.payoutSections = buildWorkbenchPayoutSections(this.periodRows);
            this._traceLoaded = true;
        } catch (e) {
            this.error = e;
            this.periodRows = [];
            this.payoutSections = [];
        } finally {
            this.isLoadingTrace = false;
        }
    }

    handleToggleRow(event) {
        const rowKey = event.target.dataset.rowkey;
        if (!rowKey) {
            return;
        }
        const checked = event.detail.checked;
        this.periodRows = this.periodRows.map((r) =>
            r.rowKey === rowKey ? { ...r, selected: checked } : r
        );
        this.payoutSections = buildWorkbenchPayoutSections(this.periodRows);
    }

    handleToggleSelectAll(event) {
        const checked = event.detail.checked;
        this.periodRows = this.periodRows.map((r) =>
            r.adjustmentEligible ? { ...r, selected: checked } : r
        );
        this.payoutSections = buildWorkbenchPayoutSections(this.periodRows);
    }

    handleOpenAdjustmentModal() {
        const ids = this.collectSelectedPayoutIds();
        if (!ids.length) {
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Selection required',
                    message: this.label.selectRowsHint,
                    variant: 'warning'
                })
            );
            return;
        }
        this.adjustmentAmount = null;
        this.adjustmentComments = '';
        this.adjustmentStatus = 'InReview';
        this.showAdjustmentModal = true;
    }

    handleCloseModal() {
        this.showAdjustmentModal = false;
    }

    handleAdjustmentAmount(event) {
        this.adjustmentAmount = event.detail.value;
    }

    handleAdjustmentComments(event) {
        this.adjustmentComments = event.detail.value;
    }

    handleAdjustmentStatus(event) {
        this.adjustmentStatus = event.detail.value;
    }

    async handleSubmitAdjustments() {
        const ids = this.collectSelectedPayoutIds();
        if (!ids.length) {
            return;
        }
        const amount = this.adjustmentAmount;
        if (amount === null || amount === undefined || amount === '') {
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Validation',
                    message: 'Enter an adjustment amount.',
                    variant: 'warning'
                })
            );
            return;
        }
        try {
            const created = await createPayoutAdjustmentsForMemberPayouts({
                rebateProgramMemberPayoutIds: ids,
                adjustmentAmount: Number(amount),
                comments: this.adjustmentComments,
                statusValue: this.adjustmentStatus
            });
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Success',
                    message: `Created ${created.length} rebate payout adjustment(s).`,
                    variant: 'success'
                })
            );
            this.showAdjustmentModal = false;
            this.periodRows = this.periodRows.map((r) => ({ ...r, selected: false }));
            this.payoutSections = buildWorkbenchPayoutSections(this.periodRows);
        } catch (e) {
            const msg =
                e.body && e.body.message
                    ? e.body.message
                    : Array.isArray(e.body)
                      ? e.body.map((x) => x.message).join(' ')
                      : e.message || 'Unknown error';
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Error',
                    message: msg,
                    variant: 'error'
                })
            );
        }
    }

    collectSelectedPayoutIds() {
        const set = new Set();
        for (const r of this.periodRows) {
            if (r.selected && r.adjustmentEligible && r.rebateProgramMemberPayoutId) {
                set.add(r.rebateProgramMemberPayoutId);
            }
        }
        return [...set];
    }
}

function findStep(steps, objectApiName) {
    return (steps || []).find((s) => s.objectApiName === objectApiName);
}

function lexUrl(recordId, objectApiName) {
    if (!recordId || !objectApiName || objectApiName === 'AggregateIdentifier') {
        return null;
    }
    return `/lightning/r/${objectApiName}/${recordId}/view`;
}

function formatCurrency(value) {
    if (value === null || value === undefined) {
        return EMPTY_CELL;
    }
    return CURRENCY_FORMATTER.format(value);
}

function rebateAttributesCell(path, productAggStep, dash) {
    if (!productAggStep) {
        return dash;
    }
    const v = path.rebateAggregateAttributes;
    if (v == null || String(v).trim() === '') {
        return dash;
    }
    return String(v);
}

function cellName(step, dash) {
    if (!step) {
        return dash;
    }
    if (step.recordName) {
        return step.recordName;
    }
    if (step.recordId) {
        return String(step.recordId);
    }
    return dash;
}

function rowFromPath(path) {
    const steps = path.steps || [];
    const member = findStep(steps, 'RebateProgramMember');
    const memberPayout = findStep(steps, 'RebateProgramMemberPayout');
    const typePayout = findStep(steps, 'ProgramRebateTypePayout');
    const payoutSrc = findStep(steps, 'ProgramRebateTypPayoutSrc');
    const productAgg = findStep(steps, 'RebateMemberProductAggregate');
    const otherAgg = findStep(steps, 'AggregateIdentifier');
    const aggregateStep = productAgg || otherAgg;
    const transactionJournal = findStep(steps, 'TransactionJournal');
    const dash = EMPTY_CELL;

    return {
        key: String(path.pathIndex),
        rowNum: path.pathIndex,
        memberName: cellName(member, dash),
        memberUrl: lexUrl(member?.recordId, member?.objectApiName),
        memberPayoutName: cellName(memberPayout, dash),
        memberPayoutUrl: lexUrl(memberPayout?.recordId, memberPayout?.objectApiName),
        typePayoutName: cellName(typePayout, dash),
        typePayoutUrl: lexUrl(typePayout?.recordId, typePayout?.objectApiName),
        payoutSrcName: cellName(payoutSrc, dash),
        payoutSrcUrl: lexUrl(payoutSrc?.recordId, payoutSrc?.objectApiName),
        rebateAmountDisplay: formatCurrency(path.calculatedRebateAmount),
        aggregateName: cellName(aggregateStep, dash),
        aggregateUrl: lexUrl(aggregateStep?.recordId, aggregateStep?.objectApiName),
        rebateAttributesDisplay: rebateAttributesCell(path, productAgg, dash),
        transactionJournalName: cellName(transactionJournal, dash),
        transactionJournalUrl: lexUrl(transactionJournal?.recordId, 'TransactionJournal'),
        opportunityName: path.opportunityName || path.opportunityId || dash,
        opportunityUrl: lexUrl(path.opportunityId, 'Opportunity'),
        memberPayoutId: memberPayout?.recordId || null
    };
}

function buildWorkbenchPayoutSections(periodRows) {
    if (!periodRows?.length) {
        return [];
    }

    const byKey = new Map();
    for (const pr of periodRows) {
        const path = pr.path;
        const display = rowFromPath(path);
        display.rowKey = pr.rowKey;
        display.selected = Boolean(pr.selected);
        display.adjustmentEligible = Boolean(pr.adjustmentEligible);
        display.checkboxDisabled = !pr.adjustmentEligible;
        const mpId = pr.rebateProgramMemberPayoutId;
        const k = mpId ? String(mpId) : NO_PAYOUT_KEY;
        let bucket = byKey.get(k);
        if (!bucket) {
            bucket = [];
            byKey.set(k, bucket);
        }
        bucket.push({ periodRow: pr, display });
    }

    const keys = [...byKey.keys()].sort((a, b) => {
        if (a === NO_PAYOUT_KEY) {
            return 1;
        }
        if (b === NO_PAYOUT_KEY) {
            return -1;
        }
        return a.localeCompare(b);
    });

    return keys.map((k) => {
        const groupRows = byKey.get(k);
        const first = groupRows[0].display;
        const noPayout = k === NO_PAYOUT_KEY;
        let rowNum = 0;
        const rows = groupRows.map((gr) => {
            rowNum += 1;
            const d = { ...gr.display, rowNum };
            return d;
        });
        return {
            key: k,
            headerRowKey: `${k}_section_hdr`,
            headingPrefix: noPayout ? SECTION_MEMBER_ONLY : SECTION_MEMBER_PAYOUT,
            primaryName: noPayout ? first.memberName : first.memberPayoutName,
            primaryUrl: noPayout ? first.memberUrl : first.memberPayoutUrl,
            rows
        };
    });
}

function buildWorkbenchFlatRows(payoutSections) {
    if (!payoutSections?.length) {
        return [];
    }
    const out = [];
    for (const section of payoutSections) {
        out.push({ isSection: true, key: section.headerRowKey, section });
        for (const row of section.rows) {
            out.push({ isSection: false, key: row.rowKey, row });
        }
    }
    return out;
}
