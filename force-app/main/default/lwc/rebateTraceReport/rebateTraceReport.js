import { LightningElement, api, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import traceFromMember from '@salesforce/apex/RebateTraceController.traceFromRebateProgramMember';

import TITLE from '@salesforce/label/c.RebateTrace_Title';
import LOADING from '@salesforce/label/c.RebateTrace_Loading';
import EMPTY from '@salesforce/label/c.RebateTrace_Empty';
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

const CURRENCY_FORMATTER = new Intl.NumberFormat(undefined, { style: 'currency', currency: 'USD' });
const NO_PAYOUT_KEY = '__no_payout__';

export default class RebateTraceReport extends LightningElement {
    @api recordId;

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
        colTransactionJournal: COL_TJ
    };

    paths;
    payoutSections = [];
    error;
    wiredTraceResult;

    @wire(traceFromMember, { rebateProgramMemberId: '$recordId' })
    wiredTrace(result) {
        this.wiredTraceResult = result;
        const { data, error } = result;
        if (data) {
            this.paths = data;
            this.error = undefined;
            this.payoutSections = buildPayoutSections(data);
        } else if (error) {
            this.error = error;
            this.paths = undefined;
            this.payoutSections = [];
        }
    }

    get hasRecordId() {
        return Boolean(this.recordId);
    }

    get isLoading() {
        return this.hasRecordId && this.paths === undefined && this.error === undefined;
    }

    get hasPayoutSections() {
        return this.payoutSections.length > 0;
    }

    get showEmpty() {
        return this.hasRecordId && !this.isLoading && !this.error && this.paths && this.paths.length === 0;
    }

    get flatTableRows() {
        const sections = this.payoutSections;
        if (!sections?.length) {
            return [];
        }
        const out = [];
        for (const section of sections) {
            out.push({ isSection: true, key: section.headerRowKey, section });
            for (const row of section.rows) {
                out.push({ isSection: false, key: `${section.key}|${row.key}`, row });
            }
        }
        return out;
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

    async handleRefresh() {
        if (this.wiredTraceResult) {
            await refreshApex(this.wiredTraceResult);
        }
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

function buildPayoutSections(paths) {
    if (!paths?.length) {
        return [];
    }

    const byKey = new Map();
    for (const path of paths) {
        const row = rowFromPath(path);
        const k = row.memberPayoutId ? String(row.memberPayoutId) : NO_PAYOUT_KEY;
        let bucket = byKey.get(k);
        if (!bucket) {
            bucket = [];
            byKey.set(k, bucket);
        }
        bucket.push(row);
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
        const first = groupRows[0];
        const noPayout = k === NO_PAYOUT_KEY;
        return {
            key: k,
            headerRowKey: `${k}_section_hdr`,
            headingPrefix: noPayout ? SECTION_MEMBER_ONLY : SECTION_MEMBER_PAYOUT,
            primaryName: noPayout ? first.memberName : first.memberPayoutName,
            primaryUrl: noPayout ? first.memberUrl : first.memberPayoutUrl,
            rows: groupRows
        };
    });
}
