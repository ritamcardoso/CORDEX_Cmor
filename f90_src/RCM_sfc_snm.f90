program read_wrfout
! Use external modules for variables and shared subroutines
use datvar_s
use shared_io_subs
use netcdf
!implicit none


! --- Read configuration using shared_io_subs subroutine

call init_cordex_environment

! --- Read Grid Information (Latitude, Longitude) ---

call read_geog

! --- Initialising grid and time counters
nz = 10
nzt = nz + 1
nhours = 24

! Determine starting hour offset
ish = 0
if (yeari /= iniyear) then
    nyr = yeari - iniyear
    loop_year = iniyear
    do iyl = 1, nyr, 1
        if ((mod(loop_year, 4) == 0 .and. mod(loop_year, 100) /= 0) .or. mod(loop_year, 400) == 0) then
            yhours = 366 * nhours
        else
            yhours = 365 * nhours
        endif
        ish = ish + yhours
        loop_year = loop_year + 1
    enddo
endif

! Initial padding for start dates
amonthi = pad_int(imonth, 2)
adayi = pad_int(iday, 2)
ahouri = pad_int(ihour, 2)
if (ihour > 0) ish = ish + ihour - 1

! --- Main Processing Loops ---
allocate(wrfv2D(nlon,nlat))
allocate(outvar(nlon,nlat), outvar_i(nlon,nlat))
allocate(acc_melt(nlon,nlat), acc_pond(nlon,nlat))

it = 0
yearf=yeari+1
!
do year = yeari, yearf,1

  write(ayear, '(i4)') year
 !
  if(year == yearf)then
    nmonths=1
  endif
!
  if(it == 0)then
    write(ayeari,'(i4)')year
    issh=0

  ! Compute time length and allocate time sensitive variables
    if ((mod(year, 4) == 0 .and. mod(year, 100) /= 0) .or. mod(year, 400) == 0) then
      days = days2
      mydays = 366
    else
      days = days1
      mydays = 365
    endif
    ntime = mydays * nhours

    if (ihour > 0) then
      nhours=nhours-ihour+1
      ntime = ntime - ihour + 1
    endif

    allocate(ttime(ntime))
    allocate(bdtime(2, ntime))
    allocate(outvar_h(nlon, nlat, ntime))
  endif

  ! Loop over months
  do month = imonth, nmonths

    ndays = days(month)
    amonth = pad_int(month, 2)
!
   if(year == yearf)then
      ndays=1
      nhours=1
    endif
!
    write(*,*)year,month

    ! Loop over days
    do day = iday, ndays
      aday = pad_int(day, 2)

      ! Loop over hours
      loop_h: do hour = ihour, nhours-1,1

        ahour = pad_int(hour, 2)

        filename = trim(dir_in)//trim(wrfile)//'_d0'//trim(dom)//'_'//ayear//'-'//amonth//'-'//aday//'_'//ahour//'_00_00'
        infile = trim(filename)

        status = nf90_open(infile, nf90_nowrite, ncid)
        call ncerror(status,'opening '//trim(infile))

        ! Read wrf var
!
        status=nf90_inq_varid(ncid,wrfvar,varid)
        call ncerror(status,'getting var id '//trim(wrfvar)//' in '//trim(infile))
!
        status=nf90_get_var(ncid,varid,wrfv2D,(/xoffset,yoffset/),(/nlon,nlat/),(/1,1/))
        call ncerror(status,'reading '//trim(wrfvar)//' from '//trim(infile))
!
        ! noahmp_acc_dt = 60 (grid ini; noahmp_output = 3 in the run): ACSNMELT + ACPONDING, the melt
        ! of the hour before this file, instead of the change of ACSNOM
        acc_hour = (noahmp_acc_dt == 60.d0)
        if (acc_hour) then
          call read_field(ncid, infile, 'ACSNMELT', acc_melt)
          call read_field(ncid, infile, 'ACPONDING', acc_pond)
        endif
!
        status=nf90_close(ncid)
        call ncerror(status,'closing '//trim(infile))
!
! Compute variable
!
        if(it == 0)then
          it=it+1
!
          outvar_i=wrfv2D

          cycle loop_h
        endif

        ish = ish + 1
        issh = issh + 1
        ttime(issh) = float(ish) - 0.5
        bdtime(1, issh) = ish - 1
        bdtime(2, issh) = ish

        call calc_snm

        outvar_h(:,:,issh)=outvar(:,:)
!
      enddo loop_h    ! end hour
!
      ihour=0
      nhours=24
!
    enddo             ! end day
    iday = 1
  enddo               ! end month

  write(ayearf, '(i4)') year

  imonth = 1
enddo
!
!  Write annual output using shared subroutine
!
call write_output
!
contains
!
!----------------------------------------------------------------------------------------------------------------------
!
subroutine calc_snm
!
outvar=huge_val                  ! CORDEX-CMIP6: missing where there is no land (was 0)
do iy=1,nlat
  do ix=1,nlon
    if(landmask(ix,iy) >0.)then
      if (acc_hour) then
        outvar(ix,iy)=(acc_melt(ix,iy)+acc_pond(ix,iy))/3600.
        if (outvar(ix,iy) > 0.) snm_acc_seen = .true.
        if (wrfv2D(ix,iy) > outvar_i(ix,iy)) snm_tot_seen = .true.
      else
        outvar(ix,iy)=(wrfv2D(ix,iy)-outvar_i(ix,iy))/3600.
      endif
    endif
    outvar_i(ix,iy)=wrfv2D(ix,iy)
  enddo
enddo
!
end subroutine calc_snm
!
!
!
subroutine write_output
! Logic to prepare filenames and call NetCDF writer
use datvar_s
use shared_io_subs
use netcdf

! noahmp_acc_dt = 60 but ACSNMELT + ACPONDING never > 0 where ACSNOM grew: no Noah-MP accumulations
if (snm_tot_seen .and. .not. snm_acc_seen) then
  print *, 'ERROR: noahmp_acc_dt = 60 in the grid ini, but ACSNMELT/ACPONDING are 0 where ACSNOM grew:'
  print *, '       the run had noahmp_output = 1 (no Noah-MP accumulations)? Set noahmp_acc_dt = 0.'
  stop 93
endif

amonthf = pad_int(month-1, 2)
adayf = pad_int(day-1, 2)
ahourf = pad_int(hour-1, 2)

freq='1hr'
call resample_output        ! output step: outstep of the header (hours; 0 = wp_step of the grid ini)
frequency=trim(adjustl(freq))

! Create output filename based on metadata
outfile=trim(dir_out)//trim(vaid)//trim(outdom)//trim(freq)//'_'//trim(time_label(ttime(1),ttime(ntime)))//'.nc'
fnameout=trim(adjustl(outfile))

if (factor /= 0.) outvar_h = outvar_h * factor

call date_and_time(date,times,zone,values)
!
!Values    1    2    3      4       5     6      7       8
!Meaning Year Month Day Time_zone  Hour Minute Second  Millisecond
!                       offset(min)
!
write(yyyy,'(i4)')values(1)
mm = pad_int(values(2), 2)
dd = pad_int(values(3), 2)
hh = pad_int(values(5), 2)
mn = pad_int(values(6), 2)
ss = pad_int(values(7), 2)

cdate=yyyy//'-'//mm//'-'//dd//'-T'//hh//':'//mn//':'//ss//'Z'
creationdate=cdate(1:len_trim(cdate))
!
! Call the shared NetCDF writer from shared_io_subs
!
call write_netcdf_rtime_3d(outvar_h, ntime, ttime, bdtime)

deallocate(ttime)
deallocate(bdtime)
deallocate(outvar_h)

end subroutine write_output


end program read_wrfout
